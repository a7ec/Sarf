const vm = require('node:vm');
const fs = require('node:fs');
const assert = require('node:assert/strict');
const path = require('node:path');
const src = fs.readFileSync(path.join(__dirname, '../Sarf/Calendar.html'),'utf8').split('<script>')[1].split('</script>')[0];
// Logic-level test harness. No layout or WebKit is simulated.
const stub = ()=>({innerHTML:'',value:'',style:{},selectedOptions:[{textContent:'recent'}],
 addEventListener(){},animate(){},querySelector(){return stub()},cloneNode(){return stub()},
 close(){},showModal(){},append(){},setAttribute(){},removeAttribute(){},classList:{add(){}},remove(){}});
function session(native){
 const els = new Map(),getElementById=k=>{if(!els.has(k))els.set(k,stub());return els.get(k)};
 const document={getElementById,querySelector:stub,createElement:stub};
 const window=native?{__SARF_NATIVE__:true,webkit:{messageHandlers:{ledger:{postMessage:native}}}}:{};
 const ctx=vm.createContext({window,document,matchMedia:()=>({matches:false}),setTimeout:()=>0,clearTimeout(){},performance:{now:()=>0},requestAnimationFrame:cb=>cb(600)});
 const run=x=>vm.runInContext(x,ctx);
 run(src);
 return {run,$:getElementById};
}
(async()=>{
 const {run,$}=session();
 assert.equal(run('data.length'),30);
 assert.equal(run('monthRows().length'),12);
 assert.equal(($('page').innerHTML.match(/data-date=/g)||[]).length,31);
 assert.equal(($('page').innerHTML.match(/class="week"/g)||[]).length,7);
 assert.match($('page').innerHTML,/عدد الصرفيات 2/);
 console.log('Monthly total', $('value').innerHTML);
 assert.match($('value').innerHTML,/1,194[.]40/);
 run("selected='2026-12-25';render()");
 assert.match($('value').innerHTML,/68.50/);
 assert.equal(($('rows').innerHTML.match(/class="row"/g)||[]).length,2);
 run("turn(-1)");assert.equal(run('prefix()'),'2026-11');
 assert.equal(run('monthRows().length'),10);
 run("turn(1);turn(1)");assert.equal(run('prefix()'),'2027-01');
 assert.equal(run('monthRows().length'),0);
 run("year=2028;month=1;render()");assert.equal(($('page').innerHTML.match(/data-date=/g)||[]).length,29);
 run("year=2026;month=11;render()");
 for(const [a,c,u] of [['١٢٫٥٠','AED',1250],['0.009','AED',0],['22,01','EUR',2201],['0.005','OMR',5],['5.2','JPY',0],['-10','AED',0],['1e2','USD',0],['41','JPY',41],['1,200.40','USD',0]])assert.equal(run('parseAmount('+JSON.stringify(a)+',"'+c+'")'),u);
 run("edit()");$('merchant').value='<b>test</b>';$('sum').value='٢٢٫٧٥';$('code').value='EUR';$('type').value='';run("$('form').onsubmit({preventDefault(){}})");
 assert.equal(run('data.length'),31);assert.equal(run('currency'),'EUR');
 assert.match($('value').innerHTML,/22.75/);assert.match($('rows').innerHTML,/&lt;b&gt;/);
 assert.doesNotMatch($('rows').innerHTML,/<b>test/);
 run("edit(data.at(-1))");$('sum').value='20';run("$('form').onsubmit({preventDefault(){}})");
 assert.equal(run('data.length'),31);assert.match($('value').innerHTML,/20.00/);
 await run("commit('delete',data.at(-1))");assert.equal(run('data.length'),30);assert.equal(run('currency'),'AED');
 run("$('sim').onclick()");assert.equal(run('data.length'),31);assert.match($('value').innerHTML,/1,232[.]90/);
 run("guide()");assert.match($('modal').innerHTML,/Merchant/);
 const messages=[];
 const app=session(async req=>{messages.push(req.op);return req.row?[req.row]:[]});
 await new Promise(resolve=>setImmediate(resolve));
 assert.equal(app.run('data.length'),0);
 assert.match(app.$('rows').innerHTML,/Apple Pay/);
 await app.run(`commit('save',{id:'',currency:'EUR',date:'2026-12-01',time:'13:10',category:'cup',merchant:'Cafe',units:300,automatic:false})`);
 assert.equal(messages.join(','),'list,save');assert.match(app.$('value').innerHTML,/3.00/);
 console.log('Calendar, arithmetic, input, CRUD and mock bridge tests passed');
})().catch(err=>{console.error(err);process.exitCode=1});
