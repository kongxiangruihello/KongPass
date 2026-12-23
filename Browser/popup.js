function detectPage() {
  if (window !== top || location.protocol !== 'https:' || document.visibilityState !== 'visible') return 'blocked';
  const fields = Array.from(document.querySelectorAll('input')).filter(el =>
    !el.disabled && !el.readOnly && !el.closest('[hidden],[inert],[aria-hidden=true]') &&
    el.getBoundingClientRect().width >= 12 && el.getBoundingClientRect().height >= 10 &&
    getComputedStyle(el).visibility === 'visible');
  const passwords = fields.filter(el=>el.type === 'password');
  const fresh = passwords.filter(el=>/new-password/i.test(el.autocomplete));
  if (fresh.length && passwords.some(el=>el.form === fresh[0].form && /current-password/i.test(el.autocomplete))) return 'update';
  if (fresh.length) return 'register';
  if (passwords.length === 1 && passwords[0].form) return 'fill';
  if (fields.some(el=>/one-time-code/i.test(el.autocomplete))) return 'otp';
  return 'other';
}
const get = id=>document.getElementById(id);
async function start() {
  const [tab] = await chrome.tabs.query({active:true,currentWindow:true});
  const url = new URL(tab.url);
  if (url.protocol !== 'https:' || url.username || url.password) throw Error();
  get('origin').textContent=url.origin;
  const [scan]=await chrome.scripting.executeScript({target:{tabId:tab.id},func:detectPage});
  const mode=scan.result;
  if (!scan.documentId || mode==='blocked') throw Error();
  const labels={
    fill:['登录页面','选择账户后填写，请自行核对并提交。'],
    register:['可能是注册页面','注册成功后，请在孔钥中手动保存新账户。'],
    update:['可能是修改密码页面','网站确认改密成功后，请在孔钥中更新密码。'],
    otp:['动态验证码','在孔钥中选择账户并复制验证码。'],
    other:['未识别出单一登录表单','可在孔钥中保存账户、更新密码或复制验证码。']
  };
  [get('title').textContent,get('tip').textContent]=labels[mode];
  const actions=get('actions');
  actions.hidden=false;
  if(mode!=='other') {
    get(mode).className='primary';
    actions.prepend(get(mode));
  }
  get('fill').disabled=mode!=='fill';
  for (const btn of actions.querySelectorAll('button')) btn.onclick=async()=>{
    for(const b of actions.querySelectorAll('button')) b.disabled=true;
    get('tip').textContent='请在本机确认…';
    try {
      const msg=await chrome.runtime.sendMessage({action:btn.id,tabId:tab.id,href:tab.url,doc:scan.documentId});
      get('tip').textContent=msg || '请重新点击扩展图标。';
    } catch { get('tip').textContent='请重新配置并加载扩展。'; }
    finally {
      for (const b of actions.querySelectorAll('button')) b.disabled=b.id==='fill' && mode!=='fill';
    }
  };
}
start().catch(()=>{
  get('origin').textContent='KongPass';
  get('title').textContent='无法访问当前页面';
  get('tip').textContent='请切换到普通 HTTPS 网站，再点击孔钥图标。';
});
