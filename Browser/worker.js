// Runs in the top document's isolated world only. Never submit a form.
function fillPage(origin, token, account) {
  const previous = globalThis.kpPending;
  if (previous) previous.cancel();
  if (window !== top || location.protocol !== 'https:' || location.origin !== origin ||
      document.visibilityState !== 'visible') return 'page';
  function visible(el) {
    if (!el || !el.isConnected || el.disabled || el.readOnly || el.closest('[inert],[hidden],[aria-hidden=true]')) return false;
    const box = el.getBoundingClientRect();
    if (box.width < 12 || box.height < 10 || box.bottom <= 0 || box.right <= 0 ||
        box.left >= innerWidth || box.top >= innerHeight) return false;
    for (let p = el; p; p = p.parentElement) {
      const style = getComputedStyle(p);
      if (style.display === 'none' || style.visibility !== 'visible' || Number(style.opacity) < 0.1) return false;
    }
    return document.elementFromPoint(box.left+box.width/2,box.top+box.height/2) === el;
  }
  const fields = Array.from(document.querySelectorAll('input'));
  const passwords = fields.filter(e => e.type === 'password' && visible(e));
  if (passwords.length !== 1) return 'form';
  const pass = passwords[0], form = pass.form;
  if (!form || /new-password|one-time-code/i.test(pass.autocomplete) ||
      new URL(form.getAttribute('action') || location.href,document.baseURI).origin !== origin ||
      Array.from(document.querySelectorAll('[formaction]')).some(e=>e.form === form &&
        new URL(e.formAction || location.href,document.baseURI).origin !== origin)) return 'form';
  const names = fields.filter(e=>e.form === form && /^(email|text|tel)$/.test(e.type) &&
      !/one-time-code|new-password/i.test(e.autocomplete) && visible(e));
  const explicit = names.filter(e=>/(^|\s)username(\s|$)/i.test(e.autocomplete));
  if (names.length > 1 && explicit.length !== 1) return 'form';
  const user = explicit[0] || names[0];
  if (pass.value) return 'occupied';
  if (!account) {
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
    globalThis.kpPending = {token,pass,user,form,href:location.href,started:performance.now(),cancel};
    return 'ready';
  }
  if (!previous || previous.href !== location.href || performance.now()-previous.started >= 60000 || token !== previous.token || pass !== previous.pass || user !== previous.user ||
      form !== previous.form || account.origin !== origin || !account.password) return 'page';
  if (user && user.value && user.value !== account.login) return 'mismatch';
  const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
  // Set both controls before dispatching events, which can cause page scripts to rebuild the form.
  if (user && account.login) set.call(user,account.login);
  set.call(pass,account.password);
  for (const el of [user,pass]) if (el) {
    el.dispatchEvent(new Event('input',{bubbles:true}));
    el.dispatchEvent(new Event('change',{bubbles:true}));
  }
  return 'ok';
}

const messages = {
  opened:'请在孔钥中确认操作', page:'请在当前 HTTPS 登录页重新点击', form:'请显示一个完整的同站登录表单，不支持内嵌框架或注册页',
  occupied:'密码框已有内容，请先核对并手动清空', mismatch:'用户名不匹配，请先清空网页用户名', locked:'未解锁或已取消', empty:'没有匹配该站点的登录账户',
  host:'请在 KongPass 设置中配置浏览器连接，或重新加载扩展', ok:'已填写，请核对后自行登录'
};
async function show(tabId, result) {
  const ok = result === 'ok';
  await chrome.action.setBadgeBackgroundColor({tabId,color:ok?'#087969':result==='opened'?'#346499':'#A74424'});
  await chrome.action.setBadgeText({tabId,text:ok?'✓':result==='opened'?'→':'!'});
  await chrome.action.setTitle({tabId,title:messages[result] || messages.host});
}
const running = new Set();
async function perform({action,tabId,href,doc}) {
  if (running.has(tabId)) return 'locked';
  running.add(tabId);
  const current = async () => {
    const latest = await chrome.tabs.get(tabId);
    return latest.active && latest.url===href && !latest.pendingUrl;
  };
  try {
    const tab = await chrome.tabs.get(tabId);
    const url = new URL(tab.url);
    if (!tab.active || tab.pendingUrl || tab.url !== href || url.protocol !== 'https:' || url.username || url.password) return 'page';
    const origin = url.origin, token = crypto.randomUUID();
    const target={tabId,documentIds:[doc]};
    if (action!=='fill') {
      const [check]=await chrome.scripting.executeScript({target,func:()=>document.visibilityState==='visible' && window===top});
      if(!check?.result || check.documentId!==doc || !(await current())) return 'page';
      const result=await chrome.runtime.sendNativeMessage('com.kongoffice.kongpass',{action,target:origin});
      return result?.status==='opened'?'opened':'host';
    }
    const [pre] = await chrome.scripting.executeScript({target,func:fillPage,args:[origin,token,null]});
    if (pre?.result !== 'ready') return pre?.result || 'page';
    if (pre.documentId!==doc || !(await current())) return 'page';
    await chrome.action.setBadgeText({tabId,text:'…'});
    const reply = await chrome.runtime.sendNativeMessage('com.kongoffice.kongpass',{origin});
    if (reply?.status !== 'ok') return reply?.status || 'host';
    const now = await chrome.tabs.get(tabId);
    if (!now.active || now.url !== tab.url || now.pendingUrl || reply.origin !== origin) return 'page';
    const [out] = await chrome.scripting.executeScript({target,func:fillPage,args:[origin,token,reply]});
    return out?.result || 'page';
  } catch { return 'host'; }
  finally { running.delete(tabId); }
}
chrome.runtime.onMessage.addListener((msg,sender,respond)=>{
  if (sender.url!==chrome.runtime.getURL('popup.html') || !['fill','otp','register','update'].includes(msg?.action)) return false;
  perform(msg).then(result=>{
    show(msg.tabId,result).catch(()=>{});
    respond(messages[result] || messages.host);
  });
  return true;
});
