const fs = require('node:fs'), vm = require('node:vm'), crypto = require('node:crypto');
const assert = require('node:assert/strict');
const manifest = JSON.parse(fs.readFileSync('Browser/manifest.json'));
const id = crypto.createHash('sha256').update(Buffer.from(manifest.key,'base64')).digest('hex').slice(0,32)
    .replace(/./g,x=>String.fromCharCode(97+parseInt(x,16)));
assert(fs.readFileSync('Sources/VaultCore/BrowserID.swift','utf8').includes('chrome-extension://'+id+'/'));
assert.deepEqual(manifest.permissions,['activeTab','scripting','nativeMessaging']);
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
const document = {baseURI:url.href,visibilityState:'visible',querySelectorAll:q=>q === 'input' ? fields : buttons,
  elementFromPoint:x=>fields.find(i=>i.x+25===x)};
const win = {};
const env = {performance:{now:()=>now},window:win,top:win,document,location:url,URL,HTMLInputElement:Input,Event,
    innerWidth:1000,innerHeight:800,getComputedStyle:()=>({visibility:'visible',opacity:'1'}),
    chrome:{runtime:{onMessage:{addListener(){}}}}};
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
now = 60001;
assert.equal(run(reply),'page');
assert.equal(pass.v,'');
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
vm.runInNewContext(popup.slice(0,popup.indexOf('const get =')),env);
env.top=win;
form.getAttribute=()=>'/sign-in';
assert.equal(env.detectPage(),'fill');
pass.autocomplete='new-password';
assert.equal(env.detectPage(),'register');
const current=new Input('password',210);
current.autocomplete='current-password';
fields.push(current);
assert.equal(env.detectPage(),'update');
fields.pop();
fields.pop();
user.autocomplete='one-time-code';
assert.equal(env.detectPage(),'otp');
document.visibilityState='hidden';
assert.equal(env.detectPage(),'blocked');
console.log('Popup form classification OK');
