'use strict';
const {contextBridge,ipcRenderer}=require('electron');
let configuration;
contextBridge.exposeInMainWorld('probe',{
 resolveConfig:async n=>configuration=await ipcRenderer.invoke('fixture-config',n),
 configuration:()=>configuration,
 sync:value=>ipcRenderer.sendSync('fixture-sync',value),
 echo:value=>ipcRenderer.invoke('fixture-echo',value),
 blob:n=>ipcRenderer.invoke('fixture-blob',n),
 check:(n,bytes)=>ipcRenderer.invoke('fixture-check',n,bytes),
 event:callback=>{
   ipcRenderer.once('fixture-event',callback);
   ipcRenderer.send('fixture-request-event','event-1');
 },
 acquirePort:nonce=>{
   const listener=(event,response)=>{if(response.nonce===nonce){ipcRenderer.off('fixture-port',listener);window.postMessage(response,'*',event.ports);}};
   ipcRenderer.on('fixture-port',listener);
   ipcRenderer.send('fixture-request-port',nonce);
 },
 processMemory:()=>process.getProcessMemoryInfo(),
 report:result=>ipcRenderer.invoke('fixture-report',result)
});
