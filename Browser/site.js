// Per-host opt-in. Match patterns do not distinguish ports, so also gate the document.
function hintSite(raw) {
  const u=new URL(raw);
  if(u.protocol!=='https:' || u.username || u.password || u.port ||
     !/^[a-z0-9-]+(?:\.[a-z0-9-]+)+$/.test(u.hostname)) return null;
  return {origin:u.origin,id:'kp-'+u.hostname,pattern:u.origin+'/*'};
}
async function enabled(site) {
  const list=await chrome.scripting.getRegisteredContentScripts({ids:[site.id]});
  return list.some(x=>x.matches.length===1 && x.matches[0]===site.pattern) &&
    await chrome.permissions.contains({origins:[site.pattern]});
}
const pendingKey=id=>'reminder:'+id;
async function setupHints(tab) {
  const el=id=>document.getElementById(id), status=el('status'), button=el('toggle');
  try {
    const key=pendingKey(tab.id);
    const note=(await chrome.storage.session.get(key))[key];
    if(note && note.origin===hintSite(tab.url)?.origin && note.until>Date.now() && await enabled(hintSite(note.origin))) {
      el('reminder').hidden=false;
      el('source').textContent=note.origin;
      el('question').textContent=note.update?'改密成功了吗？确认后在 KongPass 中更新。':'登录或注册成功了吗？确认后在 KongPass 中手动保存。';
      el('saveNew').hidden=note.update;
      for(const [id,action] of [['saveNew','register'],['renew','update'],['skip',null]]) {
        el(id).onclick=async()=>{
          const latest=(await chrome.storage.session.get(key))[key];
          const current=await chrome.tabs.get(tab.id);
          if(!current.active || current.pendingUrl || hintSite(current.url)?.origin!==note.origin || latest?.origin!==note.origin || latest?.until!==note.until || note.until<=Date.now() || !await enabled(hintSite(note.origin))) {
            status.textContent='提醒已过期。';return;
          }
          if(action) {
            const reply=await chrome.runtime.sendNativeMessage('com.kongoffice.kongpass',{action,target:note.origin}).catch(()=>null);
            if(reply?.status!=='opened'){status.textContent='无法打开 KongPass，请检查本机连接。';return;}
          }
          if((await chrome.storage.session.get(key))[key]?.until!==note.until) return;
          await chrome.storage.session.remove(key);
          await chrome.action.setBadgeText({tabId:tab.id,text:''});
          el('reminder').hidden=true;
        };
      }
    }
    const site=hintSite(tab.url);
    if(!site) return;
    let on=await enabled(site);
    function draw(){
      button.hidden=false;
      button.textContent=on?'关闭此网站的输入框提示':'在此网站开启输入框提示';
    }
    draw();
    button.onclick=async()=>{
      button.disabled=true;
      const origins=[site.pattern], ids=[site.id];
      try {
        if(on) {
          await chrome.scripting.unregisterContentScripts({ids});
          await chrome.permissions.remove({origins});
          await chrome.storage.session.remove(key);
          await chrome.action.setBadgeText({tabId:tab.id,text:''});
          await chrome.tabs.sendMessage(tab.id,{stopHints:true}).catch(()=>{});
          el('reminder').hidden=true;
          status.textContent='已关闭此网站提示。';
        } else {
          if(!await chrome.permissions.request({origins})) {status.textContent='未授权。仍可手动填写。';return;}
          const files=['form.js','inline.js'];
          if(!await enabled(site)) {
            const stale=await chrome.scripting.getRegisteredContentScripts({ids});
            if(stale.length) await chrome.scripting.unregisterContentScripts({ids});
            await chrome.scripting.registerContentScripts([{id:site.id,matches:origins,js:files,runAt:'document_idle',allFrames:false,persistAcrossSessions:true}]);
          }
          const now=await chrome.tabs.get(tab.id);
          if(now.active && now.url===tab.url && !now.pendingUrl) {
            await chrome.scripting.executeScript({target:{tabId:tab.id},files});
          }
          status.textContent='已开启。登录卡片会主动出现，点击登录或其他登录信息，在 Mac 上验证。';
        }
      } catch {status.textContent='设置未完成，请刷新网页并检查扩展的网站权限。';}
      finally {on=await enabled(site);draw();button.disabled=false;}
    };
  } catch {status.textContent='无法读取站点设置，请重新加载 KongPass 扩展。';}
}

function manageSites(){
  const panel=document.getElementById('permissions'), list=document.getElementById('sites');
  async function render(){
    const scripts=await chrome.scripting.getRegisteredContentScripts();
    list.replaceChildren();
    for(const script of scripts) {
      if(!script.id.startsWith('kp-') || script.matches.length!==1) continue;
      const site=hintSite(script.matches[0]);
      if(!site || site.id!==script.id || site.pattern!==script.matches[0]) continue;
      const row=document.createElement('div'), name=document.createElement('span'), remove=document.createElement('button');
      name.textContent=site.origin;
      remove.textContent='撤销';
      remove.onclick=async()=>{
        remove.disabled=true;
        try {
          await chrome.scripting.unregisterContentScripts({ids:[site.id]});
          await chrome.permissions.remove({origins:[site.pattern]});
          const notes=await chrome.storage.session.get(null);
          for(const [key,note] of Object.entries(notes)) if(key.startsWith('reminder:') && note.origin===site.origin) {
            await chrome.storage.session.remove(key);
            await chrome.action.setBadgeText({tabId:Number(key.split(':')[1]),text:''}).catch(()=>{});
          }
          location.reload();
        } catch {list.textContent='未能完成撤销，请在浏览器的扩展设置中检查网站访问权限。';}
      };
      row.append(name,remove);list.append(row);
    }
    if(!list.childElementCount)list.textContent='暂无已开启的网站';
  }
  panel.ontoggle=()=>{if(panel.open)render().catch(()=>{list.textContent='读取失败，请重新加载扩展。';});};
}
