'use strict';
const {app,BrowserWindow,session}=require('electron'),path=require('node:path');
const scheme='scion-workbench-asset',host='fixture.invalid',allowed=new Map([
 ['/index.html','index.html'],['/screen.css','screen.css'],['/screen.js','screen.js']]);
let window,requests=new Set(),finished=false;
function result(what,extra={}){console.log('SCION_PUBLIC_ROUTE '+JSON.stringify({what,requested:[...requests].sort(),...extra}));}
app.whenReady().then(()=>{
 const ok=session.defaultSession.protocol.registerFileProtocol(scheme,(request,reply)=>{
  const u=new URL(request.url);
  if(request.method!=='GET'||u.hostname!==host||u.search||u.hash||!allowed.has(u.pathname)){reply({error:-6});return;}
  requests.add(allowed.get(u.pathname));result('served',{resource:allowed.get(u.pathname)});
  reply({path:path.join(__dirname,allowed.get(u.pathname))});
 });
 result('registered',{registered:ok!==false});
 window=new BrowserWindow({width:680,height:410,show:true,webPreferences:{sandbox:true,contextIsolation:true,nodeIntegration:false}});
 window.webContents.setWindowOpenHandler(()=>({action:'deny'}));
 window.webContents.on('page-title-updated',(_e,title)=>{if(title==='Scion resource view ready'&&!finished){finished=true;result('document-ready');}});
 window.webContents.on('did-finish-load',()=>result('did-finish-load'));
 window.webContents.on('did-fail-load',(_e,code)=>result('did-fail-load',{code}));
 window.webContents.on('render-process-gone',(_e,d)=>result('renderer-ended',{reason:d.reason}));
 window.loadURL(scheme+'://'+host+'/index.html').catch(e=>result('load-rejected',{code:e.code||'unknown'}));
});app.on('window-all-closed',()=>app.quit());
