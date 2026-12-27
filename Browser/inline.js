(() => {
  if(window!==top || location.protocol!=='https:' || location.port || new URL(location.href).username ||
     new URL(location.href).password || globalThis.kpHints) return;
  const watch=new AbortController(), signal=watch.signal;
  const send=(kind,extra={})=>chrome.runtime.sendMessage({inline:true,kind,...extra});
  let field,host,mode,tip,timeout,serial=0,filled,frame;
  function clear() {
    serial++;
    cancelAnimationFrame(frame);
    clearTimeout(timeout);
    host?.remove();
    host=field=tip=mode=null;
  }
  function stop() {
    clear();closeNotice();watch.abort();delete globalThis.kpHints;
    chrome.runtime.onMessage.removeListener(revoke);
  }
  function revoke(msg){if(msg?.stopHints) stop();}
  chrome.runtime.onMessage.addListener(revoke);
  globalThis.kpHints=true;
  function place(){
    if(!host) return;
    if(!field?.isConnected || field!==document.activeElement) return clear();
    const r=field.getBoundingClientRect();
    if(r.width<90 || r.height<18 || r.right<24 || r.bottom<20 || r.left>innerWidth || r.top>innerHeight) return clear();
    const left=Math.max(0,Math.min(innerWidth-30,r.right-35));
    host.style.setProperty('left',left+'px','important');
    host.style.setProperty('top',(r.top+r.height/2-13)+'px','important');
    tip.style.left=Math.max(4,Math.min(innerWidth-222,r.left))-left+'px';
    tip.style.top=(r.top>64 ? -r.height/2-40 : r.height/2+19)+'px';
  }
  const labels={fill:'选择账户并填写',username:'选择账户填写用户名',password:'选择账户填写密码',
    otp:'选择账户填写验证码',register:'生成新账户密码',update:'生成替换密码'};
  async function focus(input) {
    clear();
    if(!(input instanceof HTMLInputElement) || input!==document.activeElement || signal.aborted) return;
    const kind=fillPage(location.origin,null,null,'hint');
    if(!Object.hasOwn(labels,kind)) return;
    const token=serial;
    try {
      if((await send('enabled'))?.result!=='enabled') return stop();
    } catch {return stop();}
    if(token!==serial || input!==document.activeElement || signal.aborted || !input.isConnected) return;
    field=input;mode=kind;
    host=document.createElement('div');
    host.style.cssText='all:initial!important;display:block!important;position:fixed!important;width:26px!important;height:26px!important;z-index:2147483647!important;';
    const root=host.attachShadow({mode:'closed'});
    const style=document.createElement('style');
    style.textContent='button{all:initial;position:absolute;box-sizing:border-box;cursor:pointer;background:#165adc;color:white;font:600 13px/1.4 -apple-system,sans-serif;border-radius:8px;box-shadow:0 3px 12px #00205135}button:hover{background:#0d439d}button:disabled{cursor:wait}.key{display:grid;place-items:center;width:26px;height:26px}.tip{padding:9px 12px;width:max-content;max-width:218px;border:1px solid #ccdaef;background:white;color:#123b78}.tip:hover{background:#edf4ff}';
    const key=document.createElement('button');
    key.className='key';key.title='KongPass · '+labels[kind];key.tabIndex=-1;
    const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
    svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('width','19');svg.setAttribute('height','19');
    const path=document.createElementNS(svg.namespaceURI,'path');
    path.setAttribute('fill','white');path.setAttribute('fill-rule','evenodd');
    path.setAttribute('d','M12 12A6 6 0 1 1 14 14L11 17L9 15L7 17L9 19L6 22H2V18Z M16 6a2 2 0 1 0 4 0a2 2 0 1 0 -4 0');
    svg.append(path);key.append(svg);
    tip=document.createElement('button');tip.className='tip';tip.tabIndex=-1;
    tip.textContent='KongPass · '+labels[kind];
    const label=tip;
    for(const b of [key,tip]) {
      b.onmousedown=e=>e.preventDefault();
      b.onclick=async e=>{
        if(!e.isTrusted || e.button!==0 || input!==field || token!==serial ||
           input!==document.activeElement || fillPage(location.origin,null,null,'hint')!==mode) return;
        e.stopPropagation();
        key.disabled=label.disabled=true;label.textContent='请在 KongPass 中验证并选择账户';
        try {
          const response=await send('choose',{mode:({otp:'otpFill',register:'prepare',update:'change'})[kind]||kind});
          if(['ok'].includes(response?.result) && input.form) filled=input.form;
          label.textContent=response?.text||'请重新打开 KongPass 扩展';
        } catch {label.textContent='请重新加载 KongPass 扩展';}
        if(token===serial) timeout=setTimeout(clear,3600);
      };
    }
    root.append(style,key,tip);document.documentElement.append(host);place();
  }
  document.addEventListener('focusin',e=>{if(e.isTrusted) focus(e.target);},{capture:true,signal});
  document.addEventListener('focusout',e=>{if(e.target===field) clear();},{capture:true,signal});
  document.addEventListener('click',e=>{
    if(e.isTrusted && !host && e.target===document.activeElement) focus(e.target);
  },{capture:true,signal});
  document.addEventListener('keydown',e=>{if(e.key==='Escape') clear();},{capture:true,signal});
  document.addEventListener('input',e=>{if(e.isTrusted){filled=null;if(e.target===field)clear();}},{capture:true,signal});
  for(const name of ['resize','scroll']) window.addEventListener(name,()=>{
    if(host){cancelAnimationFrame(frame);frame=requestAnimationFrame(place);}
  },{capture:true,signal});
  window.addEventListener('pagehide',clear,{signal});
  document.addEventListener('visibilitychange',()=>{if(document.hidden)clear();},{signal});
  let notification,noticeTimer,noticeUntil=0;
  function closeNotice() {
    clearTimeout(noticeTimer);
    notification?.remove();
    notification=null;
  }
  function remind(reply) {
    const {result,until}=reply||{};
    if(!['renew','remember'].includes(result) || signal.aborted || !Number.isSafeInteger(until) ||
       until<=Date.now() || until<=noticeUntil) return;
    closeNotice();
    noticeUntil=until;
    const panel=document.createElement('div');
    notification=panel;
    panel.style.cssText='all:initial!important;display:block!important;position:fixed!important;bottom:18px!important;right:18px!important;z-index:2147483646!important;pointer-events:none!important;';
    const root=panel.attachShadow({mode:'closed'});
    const style=document.createElement('style');
    style.textContent='section{pointer-events:auto;background:#123972;color:white;font:14px/1.5 -apple-system,sans-serif;padding:16px;border-radius:14px;box-shadow:0 6px 30px #001b4040;width:288px}strong{display:block;margin-bottom:6px;overflow-wrap:anywhere}button{cursor:pointer;border:0;background:white;color:#17468f;font:600 13px -apple-system,sans-serif;padding:8px 10px;border-radius:8px;margin:10px 6px 0 0}button:last-child{background:#ffffff1f;color:white}button:disabled{opacity:.55}';
    const card=document.createElement('section'), title=document.createElement('strong'), text=document.createElement('div');
    title.textContent='KongPass · '+location.host;
    text.textContent=result==='renew'?'网站已接受新密码？请在 Mac 上核对原账户。':'登录或注册成功？请在 Mac 上确认保存。';
    card.append(title,text);
    const buttons=[];
    for(const [mode,label] of [['register','新建账户'],['update','更新密码'],['skip','忽略']]) {
      if(result==='renew' && mode==='register') continue;
      const button=document.createElement('button');
      button.type='button';button.textContent=label;buttons.push(button);
      button.onclick=async event=>{
        if(!event.isTrusted || event.button!==0 || notification!==panel || document.hidden || button.disabled) return;
        event.stopPropagation();
        buttons.forEach(b=>b.disabled=true);
        const answer=await send('reminderAction',{mode,until}).catch(()=>null);
        if(notification!==panel) return;
        if(['opened','dismissed'].includes(answer?.result)) return closeNotice();
        text.textContent=answer?.text||'请重新打开 KongPass 扩展。';
        buttons.forEach(b=>b.disabled=false);
      };
      card.append(button);
    }
    root.append(style,card);
    document.documentElement.append(panel);
    noticeTimer=setTimeout(closeNotice,Math.min(18000,until-Date.now()));
  }
  document.addEventListener('keydown',e=>{if(e.isTrusted && e.key==='Escape')closeNotice();},{capture:true,signal});
  window.addEventListener('pagehide',closeNotice,{signal});
  send('notice').then(remind).catch(()=>{});
  // A single-page login can replace the active input without a navigation.
  let pending=0;
  const observe=new MutationObserver(()=>{
    if(pending || signal.aborted || !(document.activeElement instanceof HTMLInputElement)) return;
    pending=requestAnimationFrame(()=>{
      pending=0;
      const active=document.activeElement;
      if(!(active instanceof HTMLInputElement)) return clear();
      const kind=fillPage(location.origin,null,null,'hint');
      if(!Object.hasOwn(labels,kind)) return clear();
      if(active!==field || kind!==mode) focus(active);
      else place();
    });
  });
  observe.observe(document.body||document.documentElement,{childList:true,subtree:true,attributes:true,
    attributeFilter:['hidden','type','autocomplete','disabled','readonly','placeholder']});
  signal.addEventListener('abort',()=>{observe.disconnect();cancelAnimationFrame(pending);});
  // A submit event does not prove acceptance. Record only the kind of reminder.
  document.addEventListener('submit',e=>{
    const form=e.target;
    if(!e.isTrusted || !navigator.userActivation.hasBeenActive || form===filled ||
       !(form instanceof HTMLFormElement) || new URL(e.submitter?.formAction && e.submitter.hasAttribute('formaction') ? e.submitter.formAction : form.action,location.href).origin!==location.origin) return;
    const passwords=Array.from(form.elements).filter(x=>x.type==='password' && !x.disabled);
    if(!passwords.length || passwords.every(x=>/one-time-code/i.test(x.autocomplete))) return;
    const descriptor=x=>[x.autocomplete,x.placeholder,x.name,x.id,x.getAttribute('aria-label'),
      ...Array.from(x.labels||[],label=>label.textContent?.slice(0,120)),
      ...(x.getAttribute('aria-labelledby')||'').split(/\s+/).filter(Boolean).slice(0,4).map(id=>document.getElementById(id)?.textContent?.slice(0,120))].join(' ');
    const update=passwords.some(x=>/new-password|新密码|确认密码|new[_ -]?pass/i.test(descriptor(x))) &&
      passwords.some(x=>/current-password|旧密码|原密码|当前密码|old[_ -]?pass/i.test(descriptor(x)));
    send('submitted',{update}).then(remind).catch(()=>{});
  },{capture:true,signal});
  if(document.hasFocus()) focus(document.activeElement);
})();
