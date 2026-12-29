// Runs in the top document's isolated world. Only a confirmed two-field login may click once.
function fillPage(origin, token, account, mode = "fill", login = false, request = null) {
  const cancelled=()=>request!=null && globalThis.kpRequest!==request;
  if(cancelled()) return 'cancelled';
  const previous = globalThis.kpPending;
  if (previous && mode !== "scan" && mode !== 'hint' && mode !== 'suggest') previous.cancel();
  if (window !== top || location.protocol !== 'https:' || location.origin !== origin ||
      document.visibilityState !== 'visible') return 'page';
  function visible(el,button=false) {
    if (!el || !el.isConnected || (!button && el.disabled) || el.readOnly || el.closest('[inert],[hidden],[aria-hidden=true]')) return false;
    const box = el.getBoundingClientRect();
    if (box.width < 12 || box.height < 10 || box.bottom <= 0 || box.right <= 0 ||
        box.left >= innerWidth || box.top >= innerHeight) return false;
    for (let p = el; p; p = p.parentElement) {
      const style = getComputedStyle(p);
      if (style.display === 'none' || style.visibility !== 'visible' || Number(style.opacity) < 0.1) return false;
    }
    const hit=document.elementFromPoint(box.left+box.width/2,box.top+box.height/2);
    return hit===el || (button && el.contains(hit));
  }
  const fields = Array.from(document.querySelectorAll('input'));
  const shown = fields.filter(el=>visible(el));
  const passwords = shown.filter(e=>e.type === 'password');
  // Use associated labels only. Never inspect input values to classify fields.
  const descriptors=e=>[e.placeholder,e.getAttribute?.('aria-label'),e.name,e.id,
    ...Array.from(e.labels || [],label=>label.textContent?.trim().slice(0,120)),
    ...(e.getAttribute?.('aria-labelledby') || '').split(/\s+/).filter(Boolean).slice(0,4)
      .map(id=>document.getElementById(id)?.textContent?.trim().slice(0,120))].filter(Boolean);
  const description=e=>descriptors(e).join(' ');
  const fresh = passwords.filter(e=>/new-password/i.test(e.autocomplete) || /新密码|确认密码|重复密码|new[_ -]?pass|confirm[_ -]?pass/i.test(description(e)));
  if (fresh.length) {
    if (mode==='suggest') return null;
    if (mode === 'hint') {
      const p = fresh[0].form;
      if (!p || document.activeElement?.form !== p || !passwords.includes(document.activeElement) ||
          !sameSite(p.getAttribute('action'))) return 'form';
    } else if (mode !== 'scan') return 'form';
    return passwords.some(e=>e.form === fresh[0].form && (/current-password/i.test(e.autocomplete) || /旧密码|原密码|当前密码|old[_ -]?pass/i.test(description(e)))) ? 'update' : 'register';
  }
  const codes = shown.filter(e=>/(^|\s)one-time-code(\s|$)/i.test(e.autocomplete));
  if (codes.length && !passwords.length) {
    if (mode==='suggest') return null;
    const code = codes[0], parent = code.form;
    if (codes.length !== 1 || !parent || !/^(text|tel|number)$/.test(code.type) ||
        fields.some(e=>e!==code && e.form===parent && (e.type==='password'||/one-time-code/i.test(e.autocomplete))) ||
        !sameSite(parent.getAttribute('action')) ||
        Array.from(document.querySelectorAll('[formaction]')).some(e=>e.form===parent && !sameSite(e.formAction))) return 'form';
    if (mode==='hint') return document.activeElement===code ? 'otp' : 'form';
    if (code.value) return 'occupied';
    if (mode==='scan') return 'otp';
    if (mode!=='otpFill') return 'form';
    if (!account) return arm({code,form:parent,kind:mode});
    if (previous && (previous.base!==document.baseURI || previous.endpoint!==parent.getAttribute('action'))) return 'changed';
    if (!previous || previous.kind!==mode || previous.code!==code || previous.form!==parent ||
        previous.token!==token || performance.now()-previous.started>=60000 ||
        previous.href!==location.href || account.origin!==origin) return 'page';
    if (!Number.isSafeInteger(account.expires) || account.expires<=Date.now()+1500) return 'expired';
    if (typeof account.code!=='string' || !/^(?:[0-9]{6}|[0-9]{8})$/.test(account.code) ||
        (code.maxLength>0 && code.maxLength<account.code.length)) return 'form';
    Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set.call(code,account.code);
    code.dispatchEvent(new Event('input',{bubbles:true}));
    code.dispatchEvent(new Event('change',{bubbles:true}));
    return 'coded';
  }
  const names = shown.filter(e=>/^(email|text|tel)$/.test(e.type) &&
    !/one-time-code|new-password|current-password/i.test(e.autocomplete) &&
    !/验证码|校验码|动态码|短信码|安全码|图形码|captcha|verification.?code|security.?code|\botp\b/i.test(description(e)));
  const marked = e=>/(^|\s)username(\s|$)/i.test(e.autocomplete);
  const accountID = e => descriptors(e).some(raw=>{
    const label=(raw||'').trim().replace(/^请(?:输入|填写)\s*/,'').replace(/[：:*＊\s]+$/,'');
    return /^(?:username|user_?id|account(?:[\s_]*id)?|login_?name|学工号|学号或工号|工号或学号|统一身份认证账号|统一身份认证帐号|校园网账号|校园网帐号|校园统一身份认证账号|校园账号|校园邮箱|学工账号|工号|学号|教工号|统一身份认证号|统一认证账号|校园卡号|账号|帐号|用户名|手机号(?:码)?|邮箱|电子邮箱)(?:\s*[/／、]\s*(?:account\s*id|user\s*id|user\s*name|student\s*id|staff\s*id|学号|工号|手机号|邮箱|用户名|账号|统一身份认证号))*$/i.test(label);
  });
  const firstStep = passwords.length === 0;
  let pass, user, form;
  if (firstStep) {
    const candidates = names.filter(e=>marked(e) || accountID(e));
    if (candidates.length !== 1) return 'form';
    user = candidates[0];
    if (names.some(e=>e!==user && e.form===user.form) ||
        fields.some(e=>e.type==='password' && e.form===user.form)) return 'form';
    form = user.form;
  } else {
    if (passwords.length !== 1 || /one-time-code/i.test(passwords[0].autocomplete)) return 'form';
    pass = passwords[0];
    form = pass.form;
    const same = names.filter(e=>e.form === form);
    let explicit = same.filter(marked);
    if (!explicit.length && same.length > 1) explicit = same.filter(accountID);
    if (same.length > 1 && explicit.length !== 1) return 'form';
    user = explicit[0] || same[0];
  }
  if (!form) return 'form';
  function sameSite(raw) {
    try {
      const dest = new URL(raw || location.href,document.baseURI);
      return dest.origin === origin && dest.protocol === 'https:' && !dest.username && !dest.password;
    } catch { return false; }
  }
  if (!sameSite(form.getAttribute('action')) ||
      Array.from(document.querySelectorAll('[formaction]')).some(e=>e.form === form && !sameSite(e.formAction))) return 'form';

  const kind = firstStep ? 'username' : user ? 'fill' : 'password';
  // Used only inside the isolated world. Do not focus, read values, or arm a fill.
  if (mode==='suggest') return {input:user || pass, kind};
  if (mode === 'hint') return (user && document.activeElement===user || pass && document.activeElement===pass) ? kind : 'form';
  if (pass?.value || (firstStep && user.value)) return 'occupied';
  if (mode === 'scan') return kind;
  if (mode !== kind) return 'form';
  function arm(binding) {
    const watch = new AbortController();
    const cancel = () => {
      if (globalThis.kpPending?.cancel === cancel) delete globalThis.kpPending;
      watch.abort();
      clearTimeout(timer);
    };
    const timer = setTimeout(cancel,60000);
    const options = {signal:watch.signal};
    document.addEventListener('visibilitychange',cancel,options);
    for(const event of ['pagehide','hashchange','popstate']) window.addEventListener(event,cancel,options);
    globalThis.kpPending = {token,endpoint:binding.form.getAttribute('action'),base:document.baseURI,...binding,href:location.href,started:performance.now(),cancel};
    return 'ready';
  }
  // Identify the same login control before verification and after the page's input handlers.
  let verification=false;
  function loginControl() {
    if (!login || mode!=='fill' || !user || !pass || !form.isConnected ||
        document.visibilityState!=='visible' || user.form!==form || pass.form!==form ||
        !visible(user) || !visible(pass) || !sameSite(form.getAttribute('action')) ||
        (form.target && form.target.toLowerCase()!=='_self') || document.querySelector('base[target]')) return null;
    const controls=Array.from(form.elements);
    verification=true;
    if (controls.some(el=>el!==user && el!==pass && el.getClientRects().length &&
        (el.matches('textarea,select') || (el.matches('input') &&
        !['submit','button','reset','checkbox','radio','hidden'].includes(el.type))))) return null;
    if (document.querySelector('input[autocomplete~="one-time-code" i],iframe[src*="captcha" i],iframe[src*="challenge" i],.g-recaptcha,.h-captcha,.cf-turnstile,[data-sitekey]')) return null;
    const challenge=/验证码|安全码|校验码|图形码|动态码|短信码|二次验证|人机验证|拖动滑块|下一步|第[一二三123]步|分步登录|双重验证|扫码确认|captcha|verification\s*code|security\s*code|one.time.password|two.factor|\botp\b|\bnext\b|step\s*\d+\s*(of|\/)\s*\d+/i;
    if (challenge.test(form.innerText || '') ||
        Array.from(document.querySelectorAll('img,iframe,canvas,[id],[class]')).some(el=>
          /captcha|turnstile|geetest|slider.verify|verify.code|verifycode|验证码/i.test(
            [el.id,el.getAttribute('class'),el.getAttribute('alt'),el.getAttribute('src')].join(' ')) &&
          el.getClientRects().length && getComputedStyle(el).visibility==='visible')) return null;
    verification=false;
    const actions=controls.filter(el=>el.matches('button,input') &&
      ['submit','image','button'].includes(el.type) && visible(el,true));
    const targets=actions.filter(el=>{
      const label=(el.matches('input') ? el.value : el.innerText) || el.getAttribute('aria-label') || el.title || '';
      return /^(?:登录|登陆|登入|立即登录|账号登录|统一登录|login|signin|signon)(?:[\/／]?(?:login|signin|signon|登录))?$/i.test(label.replace(/\s/g,''));
    });
    if (targets.length!==1 || actions.some(el=>el!==targets[0] && el.type!=='button')) return null;
    const button=targets[0];
    if ((account && (button.matches(':disabled') || button.getAttribute('aria-disabled')==='true')) ||
        (button.formTarget && button.formTarget.toLowerCase()!=='_self') ||
        !sameSite(button.getAttribute('formaction') || form.getAttribute('action')) ||
        controls.some(el=>el.hasAttribute('formaction') && !sameSite(el.getAttribute('formaction')))) return null;
    const method=(button.getAttribute('formmethod') ?? form.getAttribute('method') ?? 'get').toLowerCase();
    if (method!=='post') return null;
    return {button,action:new URL((button.getAttribute('formaction') ?? form.getAttribute('action')) || location.href,document.baseURI).href};
  }
  if (!account) return arm({pass,user,form,kind,control:loginControl()});
  if (!previous || previous.href !== location.href || performance.now()-previous.started >= 60000 || token !== previous.token || pass !== previous.pass || user !== previous.user ||
      form !== previous.form || account.origin !== origin || previous.kind !== kind || (firstStep ? !account.login : !account.password)) return 'page';
  if (previous.base!==document.baseURI || previous.endpoint!==form.getAttribute('action')) return 'changed';
  if (user && user.value && user.value !== account.login) return 'mismatch';
  const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
  // Keep observing while the page handles input, including deferred validation.
  const fill=()=>{
    if (user && account.login) set.call(user,account.login);
    if (pass) set.call(pass,account.password);
    for (const el of [user,pass]) if (el) {
      el.dispatchEvent(new Event('input',{bubbles:true}));
      el.dispatchEvent(new Event('change',{bubbles:true}));
    }
  };
  if (!login) {
    fill();
    return firstStep ? 'named' : 'ok';
  }
  return (async()=>{
    const watch=new AbortController(), opts={capture:true,signal:watch.signal};
    let submitted=false,interrupted=false;
    const stop=()=>{interrupted=true;};
    document.addEventListener('submit',e=>{if(e.target===form) submitted=true;},opts);
    for(const name of ['visibilitychange','pointerdown','keydown','pagehide','popstate','hashchange'])
      window.addEventListener(name,stop,opts);
    globalThis.kpSubmittingForm=form;
    try {
      fill();
      // Never retry. Give site handlers one short window to submit or show a challenge.
      if(!submitted) await new Promise(done=>setTimeout(done,140));
      if(submitted) return 'submitted';
      if(interrupted || cancelled() || location.href!==previous.href || document.baseURI!==previous.base ||
         previous.endpoint!==form.getAttribute('action') || performance.now()-previous.started>=60000 ||
         !account.login || user.value!==account.login || pass.value!==account.password) return 'manual';
      const current=loginControl();
      if (!current) return verification?'verify':'manual';
      if (previous.control?.button!==current.button || previous.control.action!==current.action ||
          form.matches(':invalid')) return 'manual';
      current.button.click();
      return submitted?'submitted':'manual';
    } finally {
      watch.abort();
      delete globalThis.kpSubmittingForm;
    }
  })();
}
