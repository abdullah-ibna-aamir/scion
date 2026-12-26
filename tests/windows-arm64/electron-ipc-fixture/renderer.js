'use strict';
const results=[];const list=document.getElementById('checks');
async function check(id,fn){try{if(!await fn())throw new Error('mismatch');results.push({id,passed:true});}catch(e){results.push({id,passed:false,error:String(e)});}const x=results[results.length-1];console.log('SCION_RENDERER_CHECK '+JSON.stringify(x));const li=document.createElement('li');li.textContent=id+': '+(x.passed?'PASS':'FAIL');list.append(li);}
function data(n){const x=new Uint8Array(n);for(let i=0;i<n;i++)x[i]=(i*31+(i>>>11))&255;return x;}
function valid(x,n){if(!x||x.length!==n)return false;for(let i=0;i<n;i++)if(x[i]!==((i*31+(i>>>11))&255))return false;return true;}
(async()=>{
 console.log('SCION_RENDERER_DOM_READY');
 await check('canvas-pixel',()=>{const c=document.getElementById('canvas').getContext('2d');c.fillStyle='#e63250';c.fillRect(0,0,80,60);c.fillStyle='#246ac0';c.fillRect(80,0,80,60);const a=c.getImageData(10,10,1,1).data,b=c.getImageData(100,10,1,1).data;return a[0]===230&&a[1]===50&&a[2]===80&&b[0]===36&&b[1]===106&&b[2]===192;});
 await check('text-canvas-ink',()=>{const c=document.createElement('canvas');c.width=300;c.height=80;document.body.append(c);const x=c.getContext('2d');x.fillStyle='#fff';x.fillRect(0,0,300,80);x.font='28px sans-serif';x.fillStyle='#000';x.fillText('Scion ABC 123',8,44);const pixels=x.getImageData(0,0,300,80).data;let ink=0;for(let i=0;i<pixels.length;i+=4)if(pixels[i]<200&&pixels[i+1]<200&&pixels[i+2]<200)ink++;console.log('SCION_TEXT_INK '+JSON.stringify({ink,width:x.measureText('Scion ABC 123').width}));return ink>100;});
 await check('DOM-edit',()=>{const input=document.getElementById('edit');let clicked=false;document.getElementById('click').addEventListener('click',()=>clicked=input.value==='edited');input.value='edited';document.getElementById('click').click();return clicked;});
 await check('bridge-present',()=>typeof window.probe?.echo==='function');
 for(const value of [null,42,true,'λ 😀',[],{a:1,b:['two',false]}]){const id=typeof value+'-'+JSON.stringify(value);await check('sync-'+id,()=>JSON.stringify(window.probe.sync(value))===JSON.stringify(value));await check('invoke-'+id,async()=>JSON.stringify(await window.probe.echo(value))===JSON.stringify(value));}
 for(const n of [0,1,16,255,4096,65536,1048576,15708472]){await check('main-to-renderer-'+n,async()=>valid(await window.probe.blob(n),n));await check('renderer-to-main-'+n,async()=>await window.probe.check(n,data(n)));}
 const deadline=(promise)=>Promise.race([promise,new Promise((_,reject)=>setTimeout(()=>reject(new Error('fixture timeout')),3500))]);
 await check('context-bridge-ipc-event',()=>deadline(new Promise((resolve,reject)=>{try{window.probe.event((_event,value)=>resolve(value.nonce==='event-1'&&valid(value.bytes,4096)));}catch(e){reject(e);}})));
 await check('sandbox-process-memory',async()=>{const m=await window.probe.processMemory();return !!m&&Object.values(m).every(v=>typeof v==='number'&&Number.isFinite(v)&&v>=0);});
 let port;
 await check('message-port-acquire',()=>deadline(new Promise((resolve,reject)=>{const listener=e=>{if(e.source===window&&e.data?.nonce==='port-1'){window.removeEventListener('message',listener);port=e.ports[0];resolve(!!port);}};window.addEventListener('message',listener);try{window.probe.acquirePort('port-1');}catch(e){reject(e);}})));
 if(port){
  port.start();
  for(const [id,x,validate] of [['string','fixture',v=>v==='fixture'],['object',{a:5},v=>v?.a===5]]) await check('message-port-'+id,async()=>{const reply=deadline(new Promise(resolve=>{port.onmessage=e=>resolve(e.data);}));port.postMessage(x);return validate(await reply);});
  for(const n of [0,1,255,4096,65536,1048576]){await check('message-port-copy-'+n,async()=>{const x=data(n);const reply=deadline(new Promise(resolve=>{port.onmessage=e=>resolve(e.data);}));port.postMessage(x);const got=await reply;console.log('SCION_PORT_RENDERER '+JSON.stringify({mode:'copy',n,tag:Object.prototype.toString.call(got),length:got?.length,bytes:got?.byteLength}));return x.length===n&&valid(got,n);});}
  // Electron MessagePortMain's public transfer list supports ports, not
  // ArrayBuffers. Report DOM transfer behavior separately as diagnostic.
  /* ArrayBuffer transfer into MessagePortMain is not part of the supported
     Electron transfer-list contract. Do not confuse its diagnostic failure
     with the ordinary copy protocol used by VS Code. */
  port.close();
 }
 for(const [name,value,validate] of [
  ['map',new Map([['k',42]]),x=>x instanceof Map&&x.get('k')===42],
  ['set',new Set([2,3]),x=>x instanceof Set&&x.has(3)],
  ['bigint',1234567890123456789n,x=>x===1234567890123456789n],
  ['date',new Date(1700000000000),x=>x instanceof Date&&x.getTime()===1700000000000],
  ['regexp',/abc/gi,x=>x instanceof RegExp&&x.test('ABC')],
  ['error',new Error('fixture-message'),x=>x instanceof Error&&x.message==='fixture-message']]) {
  await check('context-bridge-'+name,async()=>validate(await window.probe.echo(value)));
 }
 for(const n of [100,1000,10000,30000]){
  const validConfig=c=>c?.product?.nameShort==='Scion test'&&c?.nls?.messages?.length===n&&c.nls.messages[0].startsWith('Message 0:')&&c.nls.messages[n-1].startsWith(`Message ${n-1}:`);
  await check('configuration-async-'+n,async()=>validConfig(await window.probe.resolveConfig(n)));
  await check('configuration-cached-sync-'+n,()=>validConfig(window.probe.configuration()));
  await check('configuration-cached-repeat-'+n,()=>validConfig(window.probe.configuration()));
 }
 const passed=results.filter(r=>r.passed).length;document.getElementById('status').textContent=`${passed}/${results.length} checks passed`;
 console.log('SCION_RENDERER_FINAL '+JSON.stringify({passed,total:results.length}));try{await window.probe.report(results);}catch(e){console.error('SCION_RENDERER_REPORT_ERROR '+String(e));}
})().catch(e=>console.error('SCION_RENDERER_FATAL '+String(e)));
