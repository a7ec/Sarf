const {spawn}=require('node:child_process');
const {mkdtempSync,rmSync}=require('node:fs');
const {pathToFileURL}=require('node:url');
const assert=require('node:assert/strict');
const dir=mkdtempSync(process.env.RUNNER_TEMP+'/sarf-ui-');
const chrome=spawn('/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
 ['--headless','--no-first-run','--disable-background-networking','--remote-debugging-pipe','--user-data-dir='+dir],
 {stdio:['ignore','ignore','inherit','pipe','pipe']});
let id=0, buf='', sessionId;
const pending=new Map();
chrome.stdio[4].setEncoding('utf8').on('data',chunk=>{
 const messages=(buf+chunk).split('\0');buf=messages.pop();
 for(const msg of messages){
  const r=JSON.parse(msg);pending.get(r.id)?.(r);pending.delete(r.id);
 }
});
function send(method,params={}){
 return new Promise((ok,fail)=>{
   pending.set(++id,r=>r.error?fail(Error(r.error.message)):ok(r.result));
   chrome.stdio[3].write(JSON.stringify({id,method,params,sessionId})+'\0');
 });
}
async function js(expression){
 const r=await send('Runtime.evaluate',{expression,returnByValue:true});
 if(r.exceptionDetails)throw Error(r.exceptionDetails.exception.description);
 return r.result.value;
}
async function wait(expr){
 for(let i=0;i<80;i++){
  if(await js(expr))return;
  await new Promise(resolve=>setTimeout(resolve,50));
 }
 throw Error(expr);
}
const timeout=setTimeout(()=>{chrome.kill();process.exit(1)},30000);
(async()=>{
 const {targetId}=await send('Target.createTarget',{url:'about:blank'});
 sessionId=(await send('Target.attachToTarget',{targetId,flatten:true})).sessionId;
 await send('Emulation.setEmulatedMedia',{features:[{name:'prefers-color-scheme',value:'dark'},{name:'prefers-reduced-motion',value:'no-preference'}]});
 await send('Page.navigate',{url:pathToFileURL('Sarf/Calendar.html').href});
 await wait("document.querySelectorAll('.day').length>0");
 for(const width of [375,393,440]){
  await send('Emulation.setDeviceMetricsOverride',{width,height:956,deviceScaleFactor:1,mobile:true});
  assert.equal(await js("getComputedStyle(document.documentElement).backgroundColor"),"rgb(255, 255, 255)");
  assert(await js("document.documentElement.scrollWidth<=innerWidth"));
  await js("document.querySelector('[data-date=\"2026-12-25\"]').click()");
  await wait("document.querySelector('#peek[open] .pin')");
  assert.equal(await js("document.querySelectorAll('.receipt .row').length"),2);
  assert(await js("document.querySelector('.receipt h2').textContent.includes('68.50')"));
  assert(await js("Math.abs(document.querySelector('.pin').getBoundingClientRect().left+document.querySelector('.pin').getBoundingClientRect().width/2-document.querySelector('.day.has.today').getBoundingClientRect().left-document.querySelector('.day.has.today').offsetWidth/2)<1"));
  await js("document.querySelector('.veil').click()");
  await wait("!document.querySelector('#peek[open]')");
  for(const step of [-1,1]){
   console.log('Motion state',await js('turn('+step+'); [reduce(),document.getElementById("page").offsetHeight,turning,prefix()]'));
   assert(await js("!!document.querySelector('.fold')"));
   await wait("!turning && !document.querySelector('.digits b')");
   assert.equal(await js('prefix()'),step===1?'2026-12':'2026-11');
  }
  assert(await js("document.querySelector('#value').textContent.includes('1,194.40')"));
  console.log('Round trip OK',width);
 }
})().catch(err=>{console.error(err);process.exitCode=1}).finally(()=>{
 clearTimeout(timeout);chrome.once('exit',()=>rmSync(dir,{recursive:true,force:true,maxRetries:3}));chrome.kill();
});
