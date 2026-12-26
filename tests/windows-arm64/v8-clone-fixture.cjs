'use strict';
const assert=require('node:assert/strict');const v8=require('node:v8');const crypto=require('node:crypto');
const {MessageChannel}=require('node:worker_threads');const cp=require('node:child_process');
const sizes=[0,1,15,16,255,256,4096,16384,65536,1048576,15708472];
function expected(n){ const data=new Uint8Array(n);for(let i=0;i<n;i++)data[i]=(i*31+(i>>>11))&255;return data; }
function digest(x){return crypto.createHash('sha256').update(x).digest('hex');}
function payload(n){const data=expected(n);return {tag:'scion-clone-'+n,number:42,items:[true,null,undefined,'Unicode: λ 😀'],map:new Map([['n',n]]),set:new Set([1,3,9]),big:0x123456789abcdefn,data};}
function verify(x,n){const ref=payload(n);assert.equal(x.tag,ref.tag);assert.equal(x.number,42);assert.deepEqual(x.items,ref.items);assert.deepEqual(x.map,ref.map);assert.deepEqual(x.set,ref.set);assert.equal(x.big,ref.big);assert.equal(x.data.length,n);assert.equal(digest(x.data),digest(ref.data));}
if(process.argv[2]==='--child'){
 process.on('message',m=>{try{verify(m.value,m.n);process.send({n:m.n,value:m.value});}catch(e){process.send({error:String(e)});}});
} else (async()=>{
 const cases=[];for(const n of sizes){for(const [kind,fn] of [['valueSerializer',x=>v8.deserialize(v8.serialize(x))],['structuredClone',x=>structuredClone(x)]]){verify(fn(payload(n)),n);cases.push(kind+':'+n);}}
 const {port1,port2}=new MessageChannel();for(const n of [0,1,4096,65536,1048576]){const received=new Promise((res,rej)=>{port2.once('message',res);port2.once('messageerror',rej);});port1.postMessage(payload(n));verify(await received,n);cases.push('messageChannel:'+n);}port1.close();port2.close();
 console.log(JSON.stringify({phase:'local',count:cases.length,passed:cases,versions:{electron:process.versions.electron,node:process.versions.node,v8:process.versions.v8},heap:v8.getHeapStatistics().heap_size_limit}));
 const child=cp.fork(__filename,['--child'],{serialization:'advanced',execArgv:[],env:{...process.env,ELECTRON_RUN_AS_NODE:'1'},stdio:['ignore','ignore','inherit','ipc']});
 const timeout=setTimeout(()=>{child.kill();console.error('IPC timed out');process.exitCode=2;},10000);
 try{for(const n of [0,1,255,4096,65536,1048576]){const result=new Promise((res,rej)=>{child.once('message',res);child.once('error',rej);});child.send({n,value:payload(n)});const got=await result;if(got.error)throw Error(got.error);verify(got.value,n);cases.push('childIPC:'+n);} console.log(JSON.stringify({phase:'IPC',count:cases.length,passed:cases.filter(s=>s.startsWith('childIPC'))}));}finally{clearTimeout(timeout);child.disconnect();child.kill();}
})().catch(e=>{console.error(String(e));process.exitCode=1;});
