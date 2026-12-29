importScripts('form.js');
importScripts('site.js');
const messages = {
  cancelled:'已取消，未填写账户', manual:'已填写，请核对并手动继续', submitted:'已触发登录，请查看网站结果',
  verify:'已填写，请完成网页验证', changed:'登录表单已变化，请重新选择账户',
  expired:'验证码即将失效，请稍后重新点击', privacy:'投影隐私模式已开启，请先在 KongPass 退出', coded:'已填写动态验证码，请核对后自行提交',
  named:'已填写用户名，请自行继续。密码页请再次点击 KongPass', opened:'请在 KongPass 中确认操作', page:'请在当前 HTTPS 登录页重新点击', form:'请显示一个完整的同站登录表单，不支持内嵌框架或注册页',
  occupied:'目标输入框已有内容，请自行核对', mismatch:'用户名不匹配，请先清空网页用户名', locked:'未解锁或已取消', empty:'没有匹配该站点的登录账户',
  host:'请在 KongPass 设置中配置浏览器连接，或重新加载扩展', ok:'已填写，请核对后自行登录'
};
async function show(tabId, result) {
  const ok = result === 'submitted' || result === 'ok' || result === 'named' || result === 'coded';
  await chrome.action.setBadgeBackgroundColor({tabId,color:ok?'#087969':result==='opened'?'#346499':'#A74424'});
  await chrome.action.setBadgeText({tabId,text:ok?'✓':['manual','verify','opened'].includes(result)?'→':result==='cancelled'?'':'!'});
  await chrome.action.setTitle({tabId,title:messages[result] || messages.host});
}
// A port belongs to a single tab and HTTPS origin. The browser holds no
// unlocked vault and no account cache. Only the next explicit step can reuse it.
const grants=new Map();
function endGrant(id) {
  const entry=grants.get(id);
  if(!entry) return;
  grants.delete(id);
  clearTimeout(entry.timer);
  entry.port.disconnect();
}
async function nativeFill(tabId,origin,action,showList=false,login=false) {
  const message=action==='fill'?{origin}:{target:origin,action};
  if(showList) message.picker='list';
  if(login && action==='fill') message.submit='confirm';
  if(!chrome.runtime.connectNative) return chrome.runtime.sendNativeMessage('com.kongoffice.kongpass',message);
  const prev=grants.get(tabId);
  let port;
  if(!showList && prev && prev.origin===origin && prev.next===action && Date.now()<prev.until) {
    port=prev.port;
    grants.delete(tabId);clearTimeout(prev.timer);
  } else {
    endGrant(tabId);
    port=chrome.runtime.connectNative('com.kongoffice.kongpass');
  }
  return new Promise(resolve=>{
    let finished=false;
    const timer=setTimeout(()=>finish({status:'locked'}),61000);
    function finish(reply){
      if(finished)return;
      finished=true;clearTimeout(timer);
      port.onMessage.removeListener(finish);
      const next=reply?.continuation;
      if(reply?.status==='ok' && reply.origin===origin &&
         ((action==='username' && next==='password') || (['fill','password'].includes(action) && next==='otpFill'))) {
        grants.set(tabId,{port,origin,next,until:Date.now()+60000,timer:setTimeout(()=>endGrant(tabId),60000)});
        delete reply.continuation;
      } else { port.disconnect(); }
      resolve(reply);
    }
    port.onDisconnect.addListener(()=>{
      const failed=chrome.runtime.lastError;
      if(grants.get(tabId)?.port===port) endGrant(tabId);
      if(!finished) finish({status:failed?'host':'locked'});
    });
    port.onMessage.addListener(finish);
    try {port.postMessage(message);} catch {finish({status:'host'});}
  });
}
chrome.tabs?.onRemoved?.addListener(endGrant);
chrome.tabs?.onUpdated?.addListener((id,change)=>{
  const entry=grants.get(id);
  if(entry && change.url && new URL(change.url).origin!==entry.origin) endGrant(id);
});
chrome.permissions?.onRemoved?.addListener(()=>{for(const id of grants.keys()) endGrant(id);});

const running = new Set();
async function perform({action,tabId,href,doc,showList=false,login=false,request=null}) {
  if (running.has(tabId)) return 'locked';
  running.add(tabId);
  let delivered=false;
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
    if (!['fill','username','password','otpFill'].includes(action)) {
      const [check]=await chrome.scripting.executeScript({target,func:()=>document.visibilityState==='visible' && window===top});
      if(!check?.result || check.documentId!==doc || !(await current())) return 'page';
      const result=await chrome.runtime.sendNativeMessage('com.kongoffice.kongpass',{action,target:origin});
      return result?.status==='privacy'?'privacy':result?.status==='opened'?'opened':'host';
    }
    const [pre] = await chrome.scripting.executeScript({target,func:fillPage,args:[origin,token,null,action,login,request]});
    if (pre?.result !== 'ready') return pre?.result || 'page';
    if (pre.documentId!==doc || !(await current())) return 'page';
    await chrome.action.setBadgeText({tabId,text:'…'});
    const reply = await nativeFill(tabId,origin,action,showList,login);
    if (reply?.status !== 'ok') return reply?.status || 'host';
    const now = await chrome.tabs.get(tabId);
    if (!now.active || now.url !== tab.url || now.pendingUrl || reply.origin !== origin) return 'page';
    if (action === 'username' && ('password' in reply || !reply.login)) return 'host';
    if (action === 'password' && ('login' in reply || !reply.password)) return 'host';
    if (action === 'otpFill') reply.expires=Number(reply.expires);
    if (action === 'otpFill' && (Object.keys(reply).some(k=>!['origin','status','code','expires'].includes(k)) ||
        !/^(?:[0-9]{6}|[0-9]{8})$/.test(reply.code) || !Number.isSafeInteger(reply.expires))) return 'host';
    const [out] = await chrome.scripting.executeScript({target,func:fillPage,args:[origin,token,reply,action,login && reply.submit==='confirmed',request]});
    delivered=['named','ok','coded','manual','verify','submitted'].includes(out?.result);
    return out?.result || 'page';
  } catch { return 'host'; }
  finally { if(!delivered) endGrant(tabId); running.delete(tabId); }
}
chrome.runtime.onMessage.addListener((msg,sender,respond)=>{
  if (sender.url!==chrome.runtime.getURL('popup.html') || !['fill','username','password','otp','otpFill','prepare','change','register','update','matches'].includes(msg?.action)) return false;
  perform(msg).then(result=>{
    show(msg.tabId,result).catch(()=>{});
    respond(messages[result] || messages.host);
  });
  return true;
});

// Only isolated top-frame code may start a request. Derive tab, document and
// origin from the browser. No username or password goes back to the overlay.
async function inlineRequest(msg,sender) {
  const tabId=sender.tab?.id, doc=sender.documentId;
  if(!Number.isInteger(tabId) || !doc || sender.frameId!==0 || sender.id!==chrome.runtime.id) return 'page';
  const site=hintSite(sender.url);
  if(!site || sender.origin!==site.origin || !await enabled(site)) return 'page';
  if(msg.kind==='enabled') return 'enabled';
  if(msg.kind==='notice') {
    const key=pendingKey(tabId), note=(await chrome.storage.session.get(key))[key];
    return note?.origin===site.origin && note.until>Date.now() ? {result:note.update?'renew':'remember',until:note.until} : 'none';
  }
  if(msg.kind==='submitted') {
    const key=pendingKey(tabId);
    const note={origin:site.origin,update:msg.update===true,until:Date.now()+120000};
    await chrome.storage.session.set({[key]:note});
    chrome.alarms.create(key,{when:note.until});
    await chrome.action.setBadgeBackgroundColor({tabId,color:'#175bc9'});
    await chrome.action.setBadgeText({tabId,text:'?'});
    return {result:updateReminder(note),until:note.until};
  }
  function updateReminder(note) { return note.update?'renew':'remember'; }
  if(msg.kind==='reminderAction') {
    const key=pendingKey(tabId), note=(await chrome.storage.session.get(key))[key];
    if(!note || note.origin!==site.origin || note.until!==msg.until || note.until<=Date.now() ||
        !['register','update','skip'].includes(msg.mode) || (note.update && msg.mode==='register')) return 'page';
    const result=msg.mode==='skip'?'dismissed':await perform({action:msg.mode,tabId,href:sender.url,doc});
    if(result==='opened'||result==='dismissed') {
      const latest=(await chrome.storage.session.get(key))[key];
      if(latest?.until===note.until && latest.origin===site.origin) {
        await chrome.storage.session.remove(key);
        await chrome.action.setBadgeText({tabId,text:''}).catch(()=>{});
      }
    }
    return result;
  }
  if(msg.kind!=='choose'|| !['fill','username','password','otpFill','prepare','change'].includes(msg.mode)) return 'page';
  const result=await perform({action:msg.mode,tabId,href:sender.url,doc,
    request:msg.request,
    login:msg.mode==='fill' && msg.login===true,
    showList:msg.showList===true && ['fill','username','password'].includes(msg.mode)});
  await show(tabId,result).catch(()=>{});
  return result;
}
chrome.runtime.onMessage.addListener((msg,sender,respond)=>{
  if(!msg?.inline) return false;
  inlineRequest(msg,sender).then(result=>respond(typeof result==='string'?{result,text:messages[result]||''}:result)).catch(()=>respond({result:'host',text:messages.host}));
  return true;
});
chrome.tabs?.onRemoved?.addListener(id=>chrome.storage.session.remove(pendingKey(id)));
chrome.alarms?.onAlarm.addListener(async({name})=>{
  if(!/^reminder:\d+$/.test(name)) return;
  const note=(await chrome.storage.session.get(name))[name];
  if(!note || note.until>Date.now()) return;
  await chrome.storage.session.remove(name);
  const tabId=Number(name.split(':')[1]);
  if(await chrome.action.getBadgeText({tabId}).catch(()=>null)==='?') await chrome.action.setBadgeText({tabId,text:''}).catch(()=>{});
});
chrome.tabs?.onUpdated?.addListener(async(tabId,change)=>{
  if(change.status!=='complete') return;
  const key=pendingKey(tabId), note=(await chrome.storage.session.get(key))[key];
  if(note && note.until>Date.now()) {
    const tab=await chrome.tabs.get(tabId).catch(()=>null);
    if(tab?.url && new URL(tab.url).origin!==note.origin) {
      await chrome.action.setBadgeText({tabId,text:''}).catch(()=>{});
    } else await chrome.action.setBadgeText({tabId,text:'?'}).catch(()=>{});
  }
});
