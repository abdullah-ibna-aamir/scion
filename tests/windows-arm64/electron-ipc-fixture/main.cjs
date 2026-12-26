'use strict';
const {app,BrowserWindow,ipcMain,MessageChannelMain}=require('electron');
const path=require('node:path');
const sizes=new Set([0,1,16,255,4096,65536,1048576,15708472]);
function data(n){const bytes=new Uint8Array(n);for(let i=0;i<n;i++)bytes[i]=(i*31+(i>>>11))&255;return bytes;}
function valid(x,n){if(!(x instanceof Uint8Array)||x.length!==n)return false;for(let i=0;i<n;i++)if(x[i]!==((i*31+(i>>>11))&255))return false;return true;}
ipcMain.on('fixture-sync',(event,value)=>{event.returnValue=value;});
ipcMain.handle('fixture-echo',(_event,value)=>value);
ipcMain.handle('fixture-blob',(_event,n)=>{if(!sizes.has(n))throw new Error('invalid fixture length');return data(n);});
ipcMain.handle('fixture-check',(_event,n,bytes)=>sizes.has(n)&&valid(bytes,n));
ipcMain.on('fixture-request-event',(event,nonce)=>event.sender.send('fixture-event',{nonce,bytes:data(4096)}));
ipcMain.on('fixture-request-port',(event,nonce)=>{
 const {port1,port2}=new MessageChannelMain();
 port2.on('message',e=>{const x=e.data;console.log('SCION_PORT_MAIN '+JSON.stringify({type:typeof x,tag:Object.prototype.toString.call(x),length:x?.length,bytes:x?.byteLength}));port2.postMessage(x);});port2.start();
 event.sender.postMessage('fixture-port',{nonce},[port1]);
});
ipcMain.handle('fixture-config',(_event,n)=>{
 if(![100,1000,10000,30000].includes(n))throw Error('invalid fixture configuration size');
 return {windowId:1,appRoot:'/fixture',userEnv:{PATH:'/usr/bin',HOME:'/fixture/home',VSCODE_CWD:'/fixture'},
  product:{nameShort:'Scion test',version:'1.0.0',features:{web:true,desktop:true},nested:[{id:'fixture',version:'v1'}]},
  zoomLevel:0,nls:{language:'en',messages:Array.from({length:n},(_,i)=>`Message ${i}: synthetic configuration for renderer clone regression 12345`)},
  workspace:{id:'fixture-workspace',uri:{scheme:'file',path:'/fixture/workspace'}},
  filesToOpenOrCreate:[{fileUri:{scheme:'file',path:'/fixture/workspace/sample.txt'},exists:true}]};
});
ipcMain.handle('fixture-report',(_event,result)=>{console.log('SCION_RENDERER_IPC_RESULT '+JSON.stringify(result));return true;});
app.whenReady().then(()=>{
 console.log('SCION_RENDERER_IPC_START '+JSON.stringify({electron:process.versions.electron,v8:process.versions.v8}));
 const win=new BrowserWindow({width:820,height:575,show:true,webPreferences:{contextIsolation:true,nodeIntegration:false,sandbox:true,preload:path.join(__dirname,'preload.cjs')}});
 win.webContents.on('render-process-gone',(_event,details)=>console.error('SCION_RENDERER_GONE '+JSON.stringify(details)));
 win.webContents.on('did-fail-load',(_event,code,desc)=>console.error('SCION_RENDERER_LOAD_FAILED '+code+' '+desc));
 win.webContents.setWindowOpenHandler(()=>({action:'deny'}));
 win.loadFile(path.join(__dirname,'index.html')).catch(e=>console.error('SCION_RENDERER_LOAD_FAILED '+String(e)));
});
app.on('window-all-closed',()=>app.quit());
