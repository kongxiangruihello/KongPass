const fs = require('node:fs'), vm = require('node:vm'), crypto = require('node:crypto');
const assert = require('node:assert/strict');
const manifest = JSON.parse(fs.readFileSync('Browser/manifest.json'));
const id = crypto.createHash('sha256').update(Buffer.from(manifest.key,'base64')).digest('hex').slice(0,32)
    .replace(/./g,x=>String.fromCharCode(97+parseInt(x,16)));
assert(fs.readFileSync('Sources/VaultCore/BrowserID.swift','utf8').includes('chrome-extension://'+id+'/'));
assert.deepEqual(manifest.permissions,['activeTab','scripting','nativeMessaging','storage','alarms']);
const url = new URL('https://login.example.org/login');
const form = {getAttribute:()=>'/sign-in',querySelectorAll:()=>[]};
class Input {
  constructor(type,x) { Object.assign(this,{type,x,form,isConnected:true,autocomplete:'',v:''}); }
  get value() { return this.v; }
  set value(s) { this.v = s; }
  getBoundingClientRect(){return {left:this.x,top:0,width:50,height:30,right:this.x+50,bottom:30};}
  closest(){return null;}
  dispatchEvent(){}
}
const user = new Input('email',0), pass = new Input('password',100), fields=[user,pass];
const buttons = [];
let now = 0;
const events=new EventTarget();
const document = {addEventListener:events.addEventListener.bind(events),baseURI:url.href,visibilityState:'visible',querySelectorAll:q=>q === 'input' ? fields : buttons,
  elementFromPoint:x=>fields.find(i=>i.x+25===x)};
const win = new EventTarget();
const env = {AbortController,setTimeout:(fn,ms)=>setTimeout(fn,ms).unref(),clearTimeout,performance:{now:()=>now},window:win,top:win,document,location:url,URL,HTMLInputElement:Input,Event,
    innerWidth:1000,innerHeight:800,getComputedStyle:()=>({visibility:'visible',opacity:'1'}),
    chrome:{runtime:{onMessage:{addListener(){}}}}};
env.importScripts=file=>vm.runInNewContext(fs.readFileSync('Browser/'+file,'utf8'),env);
vm.runInNewContext(fs.readFileSync('Browser/worker.js','utf8'),env);
const run = reply=>env.fillPage(url.origin,'token',reply);
const reply = {login:'fixture',password:'test-only',origin:url.origin};
assert.equal(run(null),'ready');
assert.equal(run(reply),'ok');
assert.equal(pass.v,'test-only');
assert.equal(user.v,'fixture');
assert.equal(run(null),'occupied');
pass.v='';
fields.push(new Input('text',220));
assert.equal(run(null),'form');
user.autocomplete='username';
assert.equal(run(null),'ready');
pass.v='manual';
assert.equal(run(reply),'occupied');
assert.equal(pass.v,'manual');
pass.v='';
assert.equal(run(null),'ready');
assert.equal(run(reply),'ok');
assert.equal(fields[2].v,'');
fields.pop();
user.autocomplete='';
pass.v='';
assert.equal(run(null),'ready');
now = 60000;
assert.equal(run(reply),'page');
assert.equal(pass.v,'');
assert.equal(run(null),'ready');
document.visibilityState='hidden';
events.dispatchEvent(new Event('visibilitychange'));
document.visibilityState='visible';
assert.equal(run(reply),'page');
assert.equal(pass.v,'');
for (const type of ['pagehide','hashchange','popstate']) {
  assert.equal(run(null),'ready');
  win.dispatchEvent(new Event(type));
  assert.equal(run(reply),'page');
  assert.equal(pass.v,'');
}
assert.equal(run(null),'ready');
url.hash = 'different';
assert.equal(run(reply),'page');
assert.equal(pass.v,'');
buttons.push({form,formAction:'https://other.example.org'});
assert.equal(run(null),'form');
buttons.pop();
assert.equal(run(reply),'page');
assert.equal(run(null),'ready');
fields[1]=new Input('password',100);
assert.equal(run(reply),'page');
assert.equal(fields[1].v,'');
fields[1]=pass;
assert.equal(run(null),'ready');
user.v='other';
assert.equal(run(reply),'mismatch');
pass.autocomplete='new-password';
assert.equal(run(null),'form');
pass.autocomplete='';
pass.readOnly=true;
assert.equal(run(null),'form');
pass.readOnly=false;
fields.push(new Input('password',200));
assert.equal(run(null),'form');
fields.pop();
form.getAttribute=()=> 'https://different.example.org/';
assert.equal(run(null),'form');
env.top={};
assert.equal(run(null),'page');
assert.equal(pass.v,'');
console.log('Browser matching and field checks OK');

assert.equal(manifest.action.default_popup,'popup.html');
const popup=fs.readFileSync('Browser/popup.js','utf8');
new vm.Script(popup);
const scan=()=>env.fillPage(url.origin,null,null,'scan');
env.top=win;
form.getAttribute=()=>'/sign-in';
assert.equal(scan(),'fill');
assert.equal(env.hintSite('https://sso.example.org/login').pattern,'https://sso.example.org/*');
for (const raw of ['http://example.org','https://u@example.org','https://example.org:8443','https://localhost']) assert.equal(env.hintSite(raw),null);
const hint=()=>env.fillPage(url.origin,null,null,'hint');
const captcha=new Input('text',260);
user.placeholder='学工号/Account ID';
fields.push(captcha);
document.activeElement=captcha;
assert.equal(hint(),'form');
document.activeElement=user;
assert.equal(hint(),'fill');
document.activeElement=pass;
assert.equal(hint(),'fill');
form.getAttribute=()=> 'https://other.example.org/login';
assert.equal(hint(),'form');
form.getAttribute=()=>'/sign-in';
fields.pop();
user.placeholder='';
assert.equal(env.kpPending,undefined);
for(const label of ['校园账号/User ID','统一身份认证账号','学号/Student ID','请输入手机号','用户名/邮箱','教工号','帐号','请输入学号']) {
  user.placeholder=label;
  captcha.placeholder=label.includes('/')?'':'请输入验证码';
  fields.push(captcha);
  assert.equal(scan(),'fill');
  fields.pop();
}
user.placeholder='';
user.labels=[{textContent:'统一认证账号：'}];
captcha.placeholder='';
captcha.labels=[{textContent:'图形码'}];
fields.push(captcha);
assert.equal(scan(),'fill');
fields.pop();
user.labels=[];
pass.placeholder='请设置新密码';
assert.equal(scan(),'register');
const oldField=new Input('password',250);
oldField.placeholder='原密码';
fields.push(oldField);
assert.equal(scan(),'update');
fields.pop();
pass.placeholder='';
console.log('Inline focus, SSO with captcha, host and cross-site restrictions OK');
pass.autocomplete='new-password';
assert.equal(scan(),'register');
const current=new Input('password',210);
current.autocomplete='current-password';
fields.push(current);
assert.equal(scan(),'update');
fields.pop();
fields.pop();
user.type='text'; user.v=''; user.autocomplete='one-time-code';
assert.equal(scan(),'otp');
document.visibilityState='hidden';
assert.equal(scan(),'page');
document.visibilityState='visible';
user.autocomplete='username';
user.v='';
assert.equal(scan(),'username');
const first = data=>env.fillPage(url.origin,'first',data,'username');
assert.equal(first(null),'ready');
assert.equal(first({origin:url.origin,login:'sample'}),'named');
assert.equal(user.v,'sample');
assert.equal(scan(),'occupied');
user.v='';
user.autocomplete='email';
assert.equal(scan(),'form');
user.labels=[{textContent:'校园卡号 *'}];
const unrelated=new Input('text',340);
unrelated.form={};
fields.push(unrelated);
assert.equal(scan(),'username');
unrelated.form=form;
assert.equal(scan(),'form');
fields.pop();
user.labels=[];
user.autocomplete='username';
assert.equal(first(null),'ready');
fields.push(pass);
pass.autocomplete='current-password';
assert.equal(first({origin:url.origin,login:'sample'}),'form');
assert.equal(user.v,'');
fields.shift();
assert.equal(scan(),'password');
const second = data=>env.fillPage(url.origin,'second',data,'password');
assert.equal(second(null),'ready');
assert.equal(second({origin:url.origin,password:'sample'}),'ok');
assert.equal(pass.v,'sample');
pass.v='';
form.getAttribute=()=> 'https://other.example.org/';
assert.equal(scan(),'form');
form.getAttribute=()=>'/sign-in';
pass.x=2000;
assert.equal(scan(),'form');
pass.x=100;
console.log('Separate login steps and form changes OK');
console.log('Popup form classification OK');

async function checkPopup() {
  const html=fs.readFileSync('Browser/popup.html','utf8');
  assert(html.indexOf('src="form.js"')>=0 && html.indexOf('src="form.js"')<html.indexOf('src="popup.js"'));
  assert.equal(manifest.version,'4.4.2');
  for (const mode of ['username','password','fill','otp','register','update','form','occupied','page']) {
    const nodes={};
    for (const [,id] of html.matchAll(/id="(\w+)"/g)) nodes[id]={id,classList:{add(){}}};
    const actions=nodes.actions;
    actions.hidden=true;
    actions.prepend=b=>actions.first=b.id;
    actions.querySelectorAll=()=>Array.from(html.matchAll(/<button id="(\w+)"/g),m=>nodes[m[1]]);
    const ctx={URL,document:{getElementById:id=>nodes[id]},fillPage:env.fillPage,
      chrome:{tabs:{query:async()=>[{id:2,url:url.href}]},scripting:{executeScript:async()=>[{documentId:'doc',result:mode}]}}};
    await vm.runInNewContext(popup,ctx);
    if(mode==='page') {assert.equal(actions.hidden,true);continue;}
    assert.equal(actions.hidden,false);
    const suggested={otp:'otpFill',register:'prepare',update:'change'}[mode];
    for(const id of ['otpFill','prepare','change']) assert.equal(nodes[id].hidden,id!==suggested);
    assert.equal(actions.first,['form','occupied'].includes(mode)?'matches':suggested||mode);
    for (const id of ['fill','username','password']) assert.equal(nodes[id].hidden,id!==mode);
  }
  console.log('Popup routing OK');
}
async function checkDispatch() {
  await checkPopup();
  const tab = {id:2,active:true,url:url.href};
  const message = {action:'otp',tabId:tab.id,href:url.href,doc:'doc'};
  const received = [];
  env.crypto=crypto;
  env.chrome.tabs={get:async()=>tab};
  env.chrome.runtime.sendNativeMessage=async(host,data)=>{
    received.push(data);
    return {status:'opened'};
  };
  env.chrome.scripting={executeScript:async()=>{ tab.active=false;return [{documentId:'doc',result:true}] }};
  assert.equal(await env.perform(message),'page');
  assert.equal(received.length,0);
  tab.active=true;
  env.chrome.scripting.executeScript=async()=>[{documentId:'different',result:true}];
  assert.equal(await env.perform(message),'page');
  assert.equal(received.length,0);
  env.chrome.scripting.executeScript=async()=>[{documentId:'doc',result:true}];
  assert.equal(await env.perform(message),'opened');
  assert.equal(JSON.stringify(received),JSON.stringify([{action:'otp',target:url.origin}]));
  let badge;
  env.chrome.action={setBadgeText:async obj=>{badge=obj.text},setBadgeBackgroundColor:async()=>{},setTitle:async()=>{}};
  for(const [result,expected] of [['ok','✓'],['opened','→'],['page','!'],['manual','→'],['verify','→'],['cancelled','']]){
    await env.show(tab.id,result);
    assert.equal(badge,expected);
  }
  received.length=0;
  assert.equal(await env.perform({...message,action:'matches'}),'opened');
  assert.equal(JSON.stringify(received),JSON.stringify([{action:'matches',target:url.origin}]));
  const calls=[];
  env.chrome.scripting.executeScript=async ({func,args})=>{
    calls.push(args);
    return [{documentId:'doc',result:func(...args)}];
  };
  env.chrome.runtime.sendNativeMessage=async(host,data)=>{
    assert.equal(data.action,'password');
    assert.equal(data.target,url.origin);
    return {origin:url.origin,status:'ok',password:'only-test'};
  };
  assert.equal(await env.perform({...message,action:'password'}),'ok');
  assert.equal(pass.v,'only-test');
  assert.equal('login' in calls.at(-1)[2],false);
  pass.v='';
  fields.splice(0,1,user);
  user.autocomplete='username';
  env.chrome.runtime.sendNativeMessage=async()=>({...reply,status:'ok'});
  assert.equal(await env.perform({...message,action:'username'}),'host');
  assert.equal(user.v,'');
  env.chrome.runtime.sendNativeMessage=async(host,data)=>{
    assert.equal(data.action,'username');
    return {origin:url.origin,status:'ok',login:'test-user'};
  };
  assert.equal(await env.perform({...message,action:'username'}),'named');
  assert.equal(user.v,'test-user');
  assert.equal('password' in calls.at(-1)[2],false);
  fields.splice(0,fields.length,user);
  user.autocomplete='one-time-code';
  user.v='';
  const code={status:'ok',origin:url.origin,code:'012345',expires:String(Date.now()+30000)};
  const otp = ()=>env.perform({...message,action:'otpFill'});
  env.chrome.runtime.sendNativeMessage=async(host,data)=>{
    assert.deepEqual(JSON.parse(JSON.stringify(data)),{action:'otpFill',target:url.origin});
    return {...code};
  };
  assert.equal(await otp(),'coded');
  assert.equal(user.v,'012345');
  assert.equal(await otp(),'occupied');
  user.v='';
  user.maxLength=1;
  assert.equal(await otp(),'form');
  delete user.maxLength;
  env.chrome.runtime.sendNativeMessage=async()=>({...code,expires:String(Date.now()-1)});
  assert.equal(await otp(),'expired');
  env.chrome.runtime.sendNativeMessage=async()=>({...code,password:'unexpected'});
  assert.equal(await otp(),'host');
  form.getAttribute=()=> 'https://another.example.org';
  assert.equal(await otp(),'form');
  form.getAttribute=()=>'/sign-in';
  env.chrome.runtime.sendNativeMessage=async()=>{
    const replacement=new Input('text',0);
    replacement.autocomplete='one-time-code';
    fields[0]=replacement;
    return {...code};
  };
  assert.equal(await otp(),'page');
  assert.equal(fields[0].v,'');
  assert.equal(user.v,'');
  fields.push(user); user.x=200;
  assert.equal(await otp(),'form');
  console.log('OTP isolated response, expiry, occupied, replacement and origin checks OK');
  console.log('Separate step dispatch and field isolation OK');
  console.log('Tab cancellation, handoff and badge checks OK');
}
checkDispatch().catch(err=>{console.error(err);process.exitCode=1;});

async function checkGrants(){
  const ports=[];
  const ctx={URL,clearTimeout,setTimeout,chrome:{runtime:{onMessage:{addListener(){}},connectNative(){
    let receive;
    const port={onMessage:{addListener(fn){receive=fn},removeListener(){}},onDisconnect:{addListener(){}},
      postMessage(msg){this.count++;receive({origin:url.origin,status:'ok',continuation:msg.action==='username'?'password':undefined})},
      count:0,disconnect(){this.closed=true}};
    ports.push(port);
    return port;
  }}}};
  ctx.importScripts=file=>vm.runInNewContext(fs.readFileSync('Browser/'+file,'utf8'),ctx);
  vm.runInNewContext(fs.readFileSync('Browser/worker.js','utf8'),ctx);
  await ctx.nativeFill(4,url.origin,'username');
  await ctx.nativeFill(5,url.origin,'password');
  assert.equal(ports.length,2);
  await ctx.nativeFill(4,url.origin,'password');
  assert.equal(ports.length,2);
  assert(ports[0].closed);
  await ctx.nativeFill(4,url.origin,'password');
  assert.equal(ports.length,3);
  await ctx.nativeFill(4,url.origin,'username');
  await ctx.nativeFill(4,'https://other.example.org','password');
  assert.equal(ports.length,5);
  assert(ports[3].closed);
  console.log('Single-use native continuation, tab and origin checks OK');
}
checkGrants().catch(err=>{console.error(err);process.exitCode=1;});
