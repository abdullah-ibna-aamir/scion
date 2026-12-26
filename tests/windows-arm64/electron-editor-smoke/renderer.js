'use strict';
const api=window.editorFixture,editor=document.getElementById('editor'),status=document.getElementById('status'),save=document.getElementById('save');
const results=[];let lastSave,changes=0;
function saveCopy(){lastSave=api.save(editor.value).then(value=>{status.textContent='Saved synthetic copy';return value;});return lastSave;}
save.addEventListener('click',saveCopy);api.onMenuSave(saveCopy);
editor.addEventListener('input',()=>{changes++;status.textContent='Edited synthetic document';});
editor.addEventListener('keydown',event=>{if((event.ctrlKey||event.metaKey)&&event.key==='s'){event.preventDefault();saveCopy();}});
async function check(id,fn){try{if(!await fn())throw Error('mismatch');results.push({id,passed:true});}catch(e){results.push({id,passed:false,error:String(e)});}const item=document.createElement('li');item.textContent=id+' '+(results.at(-1).passed?'PASS':'FAIL');document.getElementById('results').append(item);}
(async()=>{
 let original,expected;
 await check('document-open',async()=>{original=await api.open();editor.value=original;return original.startsWith('Scion original document\n')&&original.includes('café')&&original.split('\n').length===82;});
 await check('menu-installed',async()=>{const m=await api.menu();return m.label==='Save test copy'&&m.enabled;});
 await check('focus-editor',()=>{editor.focus();return document.activeElement===editor;});
 await check('select-text',()=>{editor.setSelectionRange(6,14);return editor.selectionStart===6&&editor.selectionEnd===14&&editor.value.slice(6,14)==='original';});
 await check('replace-selection',()=>{expected=original.replace('Scion original document','Scion edited document');editor.setRangeText('edited',6,14,'end');editor.dispatchEvent(new Event('input',{bubbles:true}));return editor.value===expected;});
 await check('input-event',()=>changes===1&&status.textContent==='Edited synthetic document');
 await check('editor-scroll',()=>{editor.scrollTop=editor.scrollHeight;return editor.scrollHeight>editor.clientHeight&&editor.scrollTop>0;});
 await check('save-button',async()=>{save.click();const r=await lastSave;return r.saves===1&&status.textContent==='Saved synthetic copy'&&r.copy===expected&&r.originalUnchanged;});
 await check('saved-copy-reopen',async()=>await api.readCopy()===expected);
 await check('keyboard-save',async()=>{editor.dispatchEvent(new KeyboardEvent('keydown',{key:'s',ctrlKey:true,bubbles:true}));const r=await lastSave;return r.saves===2&&r.copy===expected&&r.originalUnchanged;});
 await check('canvas-text-visible',()=>{const c=document.getElementById('icon'),ctx=c.getContext('2d');ctx.fillStyle='#ffffff';ctx.fillRect(0,0,140,45);ctx.font='20px sans-serif';ctx.fillStyle='#000000';ctx.fillText('Scion editor',5,29);const pixels=ctx.getImageData(0,0,140,45).data;let ink=0;for(let i=0;i<pixels.length;i+=4)if(pixels[i]<220&&pixels[i+1]<220&&pixels[i+2]<220)ink++;return ink>100&&ctx.measureText('Scion editor').width>60;});
 await check('resize-editor',async()=>{const old=innerWidth;const requested=await api.resize();for(let i=0;i<20&&innerWidth<=old;i++)await new Promise(r=>setTimeout(r,75));return requested[0]===900&&requested[1]===600&&innerWidth>old;});
 await check('editor-contents-after-resize',()=>editor.value===expected);
 await check('editor-layout',()=>{const r=editor.getBoundingClientRect(),toolbar=save.getBoundingClientRect();return r.width>400&&r.height>250&&toolbar.width>70&&toolbar.height>20&&r.right<=innerWidth+1;});
 status.textContent=results.filter(x=>x.passed).length+'/'+results.length+' ordinary editor checks passed';
 await api.report(results);
})().catch(e=>console.error('SCION_EDITOR_FATAL '+String(e)));
