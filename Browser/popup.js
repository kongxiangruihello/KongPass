const get = id=>document.getElementById(id);
const labels = {
  fill:['登录账户','请核对上方网址。选择账户后填写用户名与密码。'],
  username:['分步登录 · 用户名','只填写用户名。进入密码页后请再次点击 KongPass。'],
  password:['分步登录 · 密码','网页未显示用户名输入框，请核对上一步使用的账户。'],
  register:['可能是注册页面','可先在 KongPass 生成并复制密码，注册成功后保存。已注册可直接新建账户。'],
  update:['可能是修改密码页面','先选账户并生成新密码，网站接受后再保存。已完成改密可直接更新。'],
  otp:['动态验证码','仅限已配置的动态验证码。请核对网址与登录账户，短信验证码请手动输入。'],
  occupied:['输入框已有内容','不会覆盖已有内容。请核对后自行继续。'],
  form:['未识别到可填写的表单','请显示单一同站登录表单，或在 KongPass 中查看匹配账户。']
};
async function start() {
  if (typeof manageSites==='function') manageSites();
  const [tab] = await chrome.tabs.query({active:true,currentWindow:true});
  if (typeof setupHints === "function") await setupHints(tab);
  const url = new URL(tab.url);
  if (url.protocol !== 'https:' || url.username || url.password || tab.pendingUrl) throw Error();
  get('origin').textContent=url.origin;
  const [scan]=await chrome.scripting.executeScript({target:{tabId:tab.id},func:fillPage,args:[url.origin,null,null,'scan']});
  const mode=scan.result;
  if (!scan.documentId || !Object.hasOwn(labels,mode)) throw Error();
  [get('title').textContent,get('tip').textContent]=labels[mode];
  const actions=get('actions');
  for (const key of ['username','password','fill']) get(key).hidden=key!==mode;
  const suggested={otp:'otpFill',register:'prepare',update:'change'}[mode];
  for(const key of ['otpFill','prepare','change']) get(key).hidden=key!==suggested;
  const lead=get(suggested || mode) || get('matches');
  lead.className='primary';
  actions.prepend(lead);
  if (!suggested && get('fill').hidden && get('username').hidden && get('password').hidden) {
    (lead.id==='matches'?get('otp'):get('matches')).classList.add('wide');
  }
  actions.hidden=false;
  const buttons=actions.querySelectorAll('button');
  for (const btn of buttons) btn.onclick=async()=>{
    if(btn.hidden || btn.disabled) return;
    for(const b of buttons) b.disabled=true;
    get('tip').textContent='请在本机确认…';
    try {
      const msg=await chrome.runtime.sendMessage({action:btn.id,tabId:tab.id,href:tab.url,doc:scan.documentId});
      get('tip').textContent=msg || '请重新点击扩展图标。';
    } catch { get('tip').textContent='请重新配置并加载扩展。'; }
    finally { for (const b of buttons) b.disabled=false; }
  };
}
start().catch(()=>{
  get('origin').textContent='KongPass';
  get('title').textContent='无法访问当前页面';
  get('tip').textContent='请切换到普通 HTTPS 网站，再点击 KongPass 图标。';
});
