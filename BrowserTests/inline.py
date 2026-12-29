"""Exercise the packaged scripts in a temporary Chromium profile with a synthetic login."""
import tempfile,shutil,json,base64
from pathlib import Path
from playwright.sync_api import sync_playwright, expect

with tempfile.TemporaryDirectory() as work,sync_playwright() as p:
    d=Path(work)/'ext'
    shutil.copytree('Browser',d)
    (d/'icon.png').write_bytes(base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='))
    m=json.loads((d/'manifest.json').read_text())
    assert 'host_permissions' not in m and 'content_scripts' not in m
    # Pre-authorize only this fake host for the headless test.
    m['host_permissions']=['https://login.example.org/*']
    (d/'manifest.json').write_text(json.dumps(m))
    ctx=p.chromium.launch_persistent_context(work+'/profile',channel='chromium',headless=True,
        args=['--disable-extensions-except='+str(d),'--load-extension='+str(d)])
    w=ctx.service_workers[0] if ctx.service_workers else ctx.wait_for_event('serviceworker',timeout=15000)
    w.evaluate("""()=>{self.calls=[];chrome.runtime.sendNativeMessage=async(h,m)=>{calls.push(m);if(self.hold)await new Promise(done=>self.resume=done);if(m.action)return {status:'opened'};return {submit:m.submit==='confirm'&&!self.legacy?'confirmed':undefined,origin:m.origin,status:'ok',login:m.picker==='list'?'alternate':'sample',password:'demo'}}}""")
    w.evaluate("""()=>{chrome.runtime.connectNative=host=>{
      let onmessage,closed;
      return {onMessage:{addListener(fn){onmessage=fn},removeListener(){}},
        onDisconnect:{addListener(fn){closed=fn}},
        postMessage(message){chrome.runtime.sendNativeMessage(host,message).then(onmessage)},
        disconnect(){closed?.()}};
    }}""")
    page=ctx.pages[0]
    page.route('**/*',lambda r:r.fulfill(content_type='text/html',body="""<!doctype html><style>input{width:320px;height:55px}form{margin:100px}</style><form method="post" onsubmit="event.preventDefault()"><input placeholder="学工号/Account ID"><br><input type=password placeholder="密码/Password"><br><button>Login</button></form>"""))
    page.goto('https://login.example.org/sso')
    user=page.locator('input').first
    user.click()
    # A non-interactive post-submit reminder can coexist with the input hint.
    host=page.locator('html>div:not([style*="pointer-events: none"])')
    expect(host).to_have_count(0)
    w.evaluate("""async()=>chrome.scripting.registerContentScripts([{id:'kp-login.example.org',matches:['https://login.example.org/*'],js:['form.js','inline.js']}])""")
    page.reload()
    expect(host).to_be_visible()
    assert page.evaluate("document.activeElement===document.body")
    assert not w.evaluate('calls')
    page.keyboard.press('Escape')
    expect(host).to_have_count(0)
    page.evaluate("document.body.append(document.createElement('span'))")
    page.wait_for_timeout(150)
    expect(host).to_have_count(0)
    user.click()
    expect(host).to_be_visible()
    assert not w.evaluate('calls')
    page.keyboard.press('Escape')
    expect(host).to_have_count(0)
    user.click()
    expect(host).to_be_visible()
    host.click()
    expect(user).to_have_value('sample')
    expect(page.locator('input').last).to_have_value('demo')
    assert w.evaluate('calls')==[{'origin':'https://login.example.org'}]
    page.locator('input').last.fill('fixture')
    page.locator('button').click()
    page.wait_for_timeout(700)
    data=w.evaluate('chrome.storage.session.get(null)')
    assert len(data)==1 and set(next(iter(data.values())))=={'origin','until','update'}
    notice=page.locator('html>div[style*="pointer-events: none"]')
    def confirm_notice(action):
        expect(notice).to_be_visible()
        rect=notice.bounding_box()
        page.mouse.click(rect['x']+48,rect['y']+rect['height']-30)
        expect(notice).to_have_count(0)
        assert w.evaluate('calls.at(-1)')=={'target':'https://login.example.org','action':action}
        assert not w.evaluate('chrome.storage.session.get(null)')
    confirm_notice('register')
    page.evaluate("""()=>{document.body.innerHTML=`<form onsubmit="event.preventDefault()"><label>原密码<input type=password></label><label>新密码<input type=password></label><button>Change</button></form>`}""")
    page.locator('button').click()
    confirm_notice('update')
    print('Native save and change prompts, no submitted credential transfer OK')
    page.evaluate('''()=>{document.body.innerHTML=`<form><label for="campus">统一认证账号：</label><input id="campus"><input aria-labelledby="cap"><span id="cap">图形码</span></form><form><input type="text"></form>`}''')
    page.locator('#campus').click()
    expect(host).to_be_visible()
    page.keyboard.press('Escape')
    page.locator('[aria-labelledby=cap]').click()
    expect(host).to_have_count(0)
    assert len(w.evaluate('calls'))==3
    print('SSO labels, first step and captcha exclusion OK')
    page.reload()
    expect(host).to_be_visible()
    page.evaluate("document.querySelector('form').action='https://other.example.org/'")
    expect(host).to_have_count(0)
    page.evaluate("document.querySelector('form').removeAttribute('action')")
    expect(host).to_be_visible()
    assert len(w.evaluate('calls'))==3
    host.click()
    expect(user).to_have_value('sample')
    expect(page.locator('input').last).to_have_value('demo')
    assert len(w.evaluate('calls'))==4
    print('Passive SSO hint, dynamic action and explicit selection OK')
    # Top capsule is inside the isolated, closed shadow root. Exercise real pointer events.
    page.set_viewport_size({'width':1000,'height':700})
    def card():
        page.reload()
        expect(host).to_be_visible()
        page.locator('form').evaluate("el=>el.style.marginTop='180px'")
        page.evaluate("window.dispatchEvent(new Event('resize'))")
        page.evaluate("window.submits=0;document.addEventListener('submit',()=>window.submits++,true)")
        page.wait_for_timeout(200)
    card()
    page.mouse.click(694,44)
    expect(host).to_have_count(0)
    assert len(w.evaluate('calls'))==4
    expect(user).to_have_value('')
    card()
    page.mouse.click(500,94)
    expect(user).to_have_value('alternate')
    expect(page.locator('input').last).to_have_value('demo')
    page.wait_for_function("window.submits===1")
    page.wait_for_timeout(150)
    assert page.evaluate("window.submits")==1
    assert w.evaluate('calls.at(-1)')=={'submit':'confirm','origin':'https://login.example.org','picker':'list'}
    card()
    page.mouse.click(645,44)
    expect(user).to_have_value('sample')
    assert w.evaluate('calls.at(-1)')=={'submit':'confirm','origin':'https://login.example.org'}
    expect(page.locator('input').last).to_have_value('demo')
    page.wait_for_function("window.submits===1")
    page.wait_for_timeout(150)
    assert page.evaluate("window.submits")==1
    assert len(w.evaluate('calls'))==6
    print('Login capsule, close and alternate account selection OK')
    def check_login(script,expected):
        card()
        page.locator('form').evaluate("(f)=>{const b=f.querySelector('button');"+script+"}")
        page.mouse.click(645,44)
        expect(user).to_have_value('sample')
        expect(page.locator('input[type=password]')).to_have_value('demo')
        page.wait_for_timeout(250)
        assert page.evaluate('window.submits')==expected,script
    check_login("b.innerHTML='<span>登 录</span>';b.disabled=true;f.oninput=()=>b.disabled=false",1)
    check_login("f.oninput=()=>{f.oninput=null;f.requestSubmit()}",1)
    check_login("b.textContent='下一步'",0)
    check_login("f.prepend('第1步，共2步')",0)
    check_login("f.insertAdjacentHTML('beforeend','<input placeholder=验证码>')",0)
    check_login("f.oninput=()=>f.append('请完成人机验证')",0)
    check_login("f.method='get'",0)
    check_login("f.append(b.cloneNode(true))",0)
    check_login("f.oninput=()=>f.action='/changed'",0)
    check_login("f.oninput=()=>b.replaceWith(b.cloneNode(true))",0)
    check_login("f.oninput=()=>{f.oninput=null;setTimeout(()=>f.requestSubmit(),35)}",1)
    check_login("f.oninput=()=>setTimeout(()=>f.append('请填写验证码'),35)",0)
    check_login("f.oninput=()=>setTimeout(()=>b.disabled=true,35)",0)
    check_login("f.oninput=()=>setTimeout(()=>f.action='/new',35)",0)
    check_login("b.disabled=true;f.oninput=()=>setTimeout(()=>b.disabled=false,35)",1)
    check_login("b.onclick=e=>e.preventDefault()",0)
    print('Deferred submission, validation and delayed challenges OK')
    for cancel in ['close','escape','change']:
        card()
        w.evaluate("self.hold=true;self.resume=null")
        page.mouse.click(645,44)
        for _ in range(100):
            if w.evaluate("!!self.resume"):break
            page.wait_for_timeout(30)
        assert w.evaluate("!!self.resume")
        if cancel=='close': page.mouse.click(694,44)
        elif cancel=='escape': page.keyboard.press('Escape')
        else: page.locator('form').evaluate("f=>f.action='/replaced'")
        w.evaluate("self.hold=false;self.resume()")
        for _ in range(100):
            if w.evaluate("running.size===0"):break
            page.wait_for_timeout(30)
        assert w.evaluate("running.size===0")
        expect(user).to_have_value('')
        expect(page.locator('input[type=password]')).to_have_value('')
        assert page.evaluate("window.submits")==0
    print('Cancelled requests and changed targets never receive late fills OK')
    w.evaluate("self.legacy=true")
    check_login("b.textContent='Sign On'",0)
    print('One submission only, challenge, staged login, ambiguous or changed forms and old bridge OK')
    page.goto('https://other.example.org/login')
    user.click()
    expect(host).to_have_count(0)
    print('SSO hint, dismissal, click, mock fill, submit reminder and host isolation OK')
    ctx.close()
