(() => {
  if(window!==top || location.protocol!=='https:' || location.port || new URL(location.href).username ||
     new URL(location.href).password || globalThis.kpHints) return;
  const watch=new AbortController(), signal=watch.signal;
  const send=(kind,extra={})=>chrome.runtime.sendMessage({inline:true,kind,...extra});
  let card,passive=false, dismissed, field,host,mode,tip,timeout,serial=0,filled,frame;
  function clear() {
    serial++;
    cancelAnimationFrame(frame);
    clearTimeout(timeout);
    host?.remove();
    card=host=field=tip=mode=null;
  }
  function cancelRequest() {
    delete globalThis.kpRequest;
    globalThis.kpPending?.cancel();
  }
  function stop() {
    cancelRequest();
    clear();closeNotice();watch.abort();delete globalThis.kpHints;
    chrome.runtime.onMessage.removeListener(revoke);
  }
  function revoke(msg){if(msg?.stopHints) stop();}
  chrome.runtime.onMessage.addListener(revoke);
  globalThis.kpHints=true;
  function place(){
    if(!host) return;
    if(!field?.isConnected || (!passive && field!==document.activeElement)) return clear();
    const r=field.getBoundingClientRect();
    if(r.width<90 || r.height<18 || r.right<24 || r.bottom<20 || r.left>innerWidth || r.top>innerHeight) return clear();
    const left=Math.max(0,Math.min(innerWidth-48,r.right-50));
    host.style.setProperty('left',left+'px','important');
    host.style.setProperty('top',(r.top+r.height/2-13)+'px','important');
    if(card) {
      const topFree=r.top>=114;
      card.hidden=innerWidth<290 || (!topFree && innerHeight-r.bottom<114);
      card.style.top=topFree?'10px':'auto';
      card.style.bottom=topFree?'auto':'10px';
    }
    tip.style.left=Math.max(4,Math.min(innerWidth-222,r.left))-left+'px';
    tip.style.top=(r.top>64 ? -r.height/2-40 : r.height/2+19)+'px';
  }
  const labels={fill:'选择账户并填写',username:'选择账户填写用户名',password:'选择账户填写密码',
    otp:'选择账户填写验证码',register:'生成新账户密码',update:'生成替换密码'};
  function candidate() {
    const active=document.activeElement;
    if(document.hidden || (active && active!==document.body && active!==document.documentElement)) return;
    const suggestion=fillPage(location.origin,null,null,'suggest');
    if(suggestion?.input instanceof HTMLInputElement && suggestion.input!==dismissed) return suggestion;
  }
  async function focus(input, preview=false) {
    clear();
    if(!(input instanceof HTMLInputElement) || (!preview && input!==document.activeElement) || signal.aborted) return;
    const kind=preview ? candidate()?.kind : fillPage(location.origin,null,null,'hint');
    if(!Object.hasOwn(labels,kind)) return;
    const token=serial;
    try {
      if((await send('enabled'))?.result!=='enabled') return stop();
    } catch {return stop();}
    if(token!==serial || signal.aborted || !input.isConnected) return;
    if(preview ? candidate()?.input!==input : input!==document.activeElement) return;
    passive=preview;
    field=input;mode=kind;
    host=document.createElement('div');
    host.style.cssText='all:initial!important;display:block!important;position:fixed!important;width:44px!important;height:26px!important;z-index:2147483647!important;';
    const root=host.attachShadow({mode:'closed'});
    const style=document.createElement('style');
    style.textContent='button{all:initial;position:absolute;box-sizing:border-box;cursor:pointer;background:#165adc;color:white;font:600 13px/1.4 -apple-system,sans-serif;border-radius:8px;box-shadow:0 3px 12px #00205135}button:hover{background:#0d439d}button:disabled{cursor:wait}.key{display:flex;align-items:center;justify-content:center;gap:3px;width:44px;height:26px;background:#112e52;border:1px solid #ffffffaa;border-radius:14px}.tip[hidden]{display:none!important}.tip{padding:9px 12px;width:max-content;max-width:218px;border:1px solid #ccdaef;background:white;color:#123b78}.tip:hover{background:#edf4ff}';
    const key=document.createElement('button');
    key.className='key';key.title='KongPass · '+labels[kind];key.tabIndex=-1;
    const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');
    svg.setAttribute('viewBox','0 0 24 24');svg.setAttribute('width','19');svg.setAttribute('height','19');
    const path=document.createElementNS(svg.namespaceURI,'path');
    path.setAttribute('fill','#ffda84');path.setAttribute('fill-rule','evenodd');
    path.setAttribute('d','M12 12A6 6 0 1 1 14 14L11 17L9 15L7 17L9 19L6 22H2V18Z M16 6a2 2 0 1 0 4 0a2 2 0 1 0 -4 0');
    svg.append(path);key.append('›',svg);key.setAttribute('aria-label',key.title);
    tip=document.createElement('button');tip.className='tip';tip.tabIndex=-1;
    tip.textContent='KongPass · '+labels[kind];
    tip.hidden=preview;
    const label=tip;
    const triggers=[key,tip];
    let more,login,subtitle;
    if(['fill','username','password'].includes(kind)) {
      // The page only sees a public hostname. Names and vault choices stay native.
      card=document.createElement('section');
      card.className='card';
      card.setAttribute('aria-label','KongPass 登录');
      const bar=document.createElement('div');
      bar.className='bar';
      const badge=document.createElement('span');
      badge.className='badge';badge.append(svg.cloneNode(true));
      const info=document.createElement('div');
      info.className='info';
      const title=document.createElement('strong');
      title.textContent=location.hostname;
      subtitle=document.createElement('span');
      subtitle.setAttribute('role','status');
      subtitle.setAttribute('aria-live','polite');
      subtitle.textContent=kind==='fill'?'KongPass · 确认后登录，遇验证码停下':'KongPass · 在 Mac 上验证并选择账户';
      info.append(title,subtitle);
      const control=(name,text)=>{
        const button=document.createElement('button');
        button.className=name;button.type='button';button.textContent=text;
        button.tabIndex=-1;button.onmousedown=e=>e.preventDefault();
        return button;
      };
      login=control('login',kind==='fill'?'登录':kind==='username'?'填账号':'填密码');
      const close=control('close','×');
      close.setAttribute('aria-label','关闭登录卡片');
      close.onclick=e=>{
        if(!e.isTrusted || e.button!==0 || token!==serial) return;
        e.stopPropagation();
        dismissed=input;cancelRequest();clear();
      };
      more=control('more','其他登录信息  ▾');
      bar.append(badge,info,login,close);
      card.append(bar,more);
      triggers.push(login,more);
      style.textContent+=`
        .card{all:initial;position:fixed;left:50%;transform:translateX(-50%);display:flex;align-items:center;flex-direction:column;width:min(448px,calc(100vw - 22px));color:#172e48;font:14px/1.3 -apple-system,BlinkMacSystemFont,sans-serif;filter:drop-shadow(0 4px 10px #09265330)}
        .card[hidden]{display:none!important}
        .bar{display:flex;box-sizing:border-box;align-items:center;width:100%;height:68px;padding:0 12px 0 15px;gap:12px;border-radius:36px;background:#fff;border:2px solid #367acb;outline:3px solid #fff}
        .badge{display:grid;place-items:center;flex:none;background:#112e52;width:36px;height:36px;border-radius:50%;box-shadow:0 0 0 3px #e7eff9}
        .info{min-width:0;flex:1;display:grid;gap:3px;text-align:left;direction:ltr}
        .info>*{overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
        .info strong{font-size:15px;font-weight:600}
        .info span{font-size:12px;color:#596777}
        .card button{position:static;box-shadow:none;background:white;color:#135faa;font:600 15px/1.3 -apple-system,BlinkMacSystemFont,sans-serif;flex:none;padding:6px;white-space:nowrap}
        .card .close{color:#303d4c;font-size:23px;font-weight:400;padding:2px 5px}
        .card .more{font-size:13px;color:#42546a;font-weight:500;border-radius:0 0 20px 20px;padding:5px 21px 7px;margin-top:2px}
        .card button:hover{background:#edf5ff;color:#004da8}
        .card button:disabled{opacity:.6}
        @media(prefers-color-scheme:dark){
          .bar,.card button{background:#182434;color:#96c8ff}
          .bar{border-color:#6cb0ff;outline-color:#182434}
          .info strong,.card .close{color:#f2f6ff}
          .info span,.card .more{color:#c4d2e5}
          .card button:hover{background:#293f59;color:#fff}
        }
        @media(max-width:380px){.bar{gap:5px;padding:0 8px}.badge{width:30px;height:30px}.info span{font-size:11px}}
      `;
      tip.hidden=true;
    }
    for(const b of triggers) {
      b.onmousedown=e=>e.preventDefault();
      b.onclick=async e=>{
        if(!e.isTrusted || e.button!==0 || input!==field || token!==serial ||
           document.hidden || key.disabled) return;
        if(preview) {
          const current=candidate();
          if(current?.input!==input || current.kind!==mode) return;
        } else if(input!==document.activeElement || fillPage(location.origin,null,null,'hint')!==mode) return;
        e.stopPropagation();
        dismissed=input;
        label.hidden=!!card && !card.hidden;
        for(const button of triggers) button.disabled=true;
        const status=text=>{ label.textContent=text; if(subtitle) subtitle.textContent=text; };
        status('请在 KongPass 中验证并选择账户');
        const request=crypto.randomUUID();
        globalThis.kpRequest=request;
        try {
          const response=await send('choose',{request,login:kind==='fill' && (b===login || b===more),showList:b===more,mode:({otp:'otpFill',register:'prepare',update:'change'})[kind]||kind});
          if(['ok','manual','submitted'].includes(response?.result) && input.form) filled=input.form;
          status(response?.text||'请重新打开 KongPass 扩展');
        } catch {status('请重新加载 KongPass 扩展');}
        finally { if(globalThis.kpRequest===request) delete globalThis.kpRequest; }
        if(token===serial) timeout=setTimeout(clear,3600);
      };
    }
    root.append(style,key,tip);if(card)root.append(card);document.documentElement.append(host);place();
  }
  document.addEventListener('focusin',e=>{if(e.isTrusted){dismissed=null;focus(e.target);}},{capture:true,signal});
  document.addEventListener('focusout',e=>{if(e.target===field) clear();},{capture:true,signal});
  document.addEventListener('click',e=>{
    if(e.isTrusted && !host && e.target===document.activeElement) focus(e.target);
  },{capture:true,signal});
  document.addEventListener('keydown',e=>{if(e.isTrusted && e.key==='Escape'){cancelRequest();dismissed=field||document.activeElement;clear();}},{capture:true,signal});
  document.addEventListener('input',e=>{if(e.isTrusted){filled=null;if(e.target===field){dismissed=field;clear();}}},{capture:true,signal});
  for(const name of ['resize','scroll']) window.addEventListener(name,()=>{
    if(host){cancelAnimationFrame(frame);frame=requestAnimationFrame(place);} else refresh();
  },{capture:true,signal});
  window.addEventListener('pagehide',()=>{cancelRequest();clear();},{signal});
  document.addEventListener('visibilitychange',()=>{if(document.hidden){cancelRequest();clear();}else refresh();},{signal});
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
  function refresh(){
    if(pending || signal.aborted || document.hidden) return;
    pending=requestAnimationFrame(()=>{
      pending=0;
      if(signal.aborted || document.hidden) return;
      const active=document.activeElement;
      if(active instanceof HTMLInputElement) {
        if(active===dismissed) return;
        const kind=fillPage(location.origin,null,null,'hint');
        if(!Object.hasOwn(labels,kind)) return clear();
        if(active!==field || kind!==mode || passive) focus(active);
        else place();
        return;
      }
      const next=candidate();
      if(!next) { if(host && !tip?.disabled) clear(); return; }
      if(next.input!==field || !passive || next.kind!==mode) focus(next.input,true);
      else place();
    });
  }
  const observe=new MutationObserver(refresh);
  observe.observe(document.body||document.documentElement,{childList:true,subtree:true,attributes:true,
    attributeFilter:['hidden','type','autocomplete','disabled','readonly','placeholder','action','formaction','aria-hidden','class']});
  window.addEventListener('pageshow',refresh,{signal});
  window.addEventListener('load',refresh,{signal});
  signal.addEventListener('abort',()=>{observe.disconnect();cancelAnimationFrame(pending);});
  // A submit event does not prove acceptance. Record only the kind of reminder.
  document.addEventListener('submit',e=>{
    const form=e.target;
    if(!e.isTrusted || !navigator.userActivation.hasBeenActive || form===filled || form===globalThis.kpSubmittingForm ||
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
  refresh();
})();
