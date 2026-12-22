// Runs in the top document's isolated world only. Never submit a form.
function fillPage(origin, token, account) {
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
    globalThis.kpPending = {token,pass,user,form,href:location.href,started:performance.now()};
    return 'ready';
  }
  const previous = globalThis.kpPending;
  delete globalThis.kpPending;
  if (!previous || previous.href !== location.href || performance.now()-previous.started > 60000 || token !== previous.token || pass !== previous.pass || user !== previous.user ||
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
  page:'请在当前 HTTPS 登录页重新点击', form:'请显示一个完整的同站登录表单，不支持内嵌框架或注册页',
  occupied:'密码框已有内容，请先核对并手动清空', mismatch:'用户名不匹配，请先清空网页用户名', locked:'未解锁或已取消', empty:'没有匹配该站点的登录账户',
  host:'请在 KongPass 设置中配置浏览器连接，或重新加载扩展', ok:'已填写，请核对后自行登录'
};
async function show(tabId, result) {
  const ok = result === 'ok';
  await chrome.action.setBadgeBackgroundColor({tabId,color:ok?'#087969':'#A74424'});
  await chrome.action.setBadgeText({tabId,text:ok?'✓':'!'});
  await chrome.action.setTitle({tabId,title:messages[result] || messages.host});
}
const running = new Set();
chrome.action.onClicked.addListener(async tab=>{
  const tabId = tab.id;
  if (running.has(tabId)) return;
  running.add(tabId);
  try {
    const url = new URL(tab.url);
    if (url.protocol !== 'https:' || url.username || url.password) return await show(tabId,'page');
    const origin = url.origin, token = crypto.randomUUID();
    const [pre] = await chrome.scripting.executeScript({target:{tabId},func:fillPage,args:[origin,token,null]});
    if (pre?.result !== 'ready' || !pre.documentId) return await show(tabId,pre?.result || 'page');
    await chrome.action.setBadgeText({tabId,text:'…'});
    const reply = await chrome.runtime.sendNativeMessage('com.kongoffice.kongpass',{origin});
    if (reply?.status !== 'ok') return await show(tabId,reply?.status || 'host');
    const now = await chrome.tabs.get(tabId);
    if (!now.active || now.url !== tab.url || now.pendingUrl || reply.origin !== origin) return await show(tabId,'page');
    const [out] = await chrome.scripting.executeScript({target:{tabId,documentIds:[pre.documentId]},func:fillPage,args:[origin,token,reply]});
    await show(tabId,out?.result || 'page');
  } catch { await show(tabId,'host').catch(()=>{}); }
  finally { running.delete(tabId); }
});
