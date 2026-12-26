'use strict';
const {ipcRenderer,contextBridge}=require('electron');
contextBridge.exposeInMainWorld('editorFixture',{
 open:()=>ipcRenderer.invoke('editor:open'),
 save:text=>ipcRenderer.invoke('editor:save',text),
 readCopy:()=>ipcRenderer.invoke('editor:read-copy'),
 menu:()=>ipcRenderer.invoke('editor:menu'),
 resize:()=>ipcRenderer.invoke('editor:resize'),
 onMenuSave:fn=>ipcRenderer.on('editor:menu-save',()=>fn()),
 report:results=>ipcRenderer.invoke('editor:report',results)
});
