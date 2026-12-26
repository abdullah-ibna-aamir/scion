'use strict';
/* Read only the publisher's named editor entry points. This does not execute
   the workbench, make network requests, or certify Chromium protocol handling. */
const fs=require('node:fs'),path=require('node:path'),{pathToFileURL,fileURLToPath}=require('node:url'),{createHash}=require('node:crypto');
const names=['vs/code/electron-browser/workbench/workbench.html','vs/code/electron-browser/workbench/workbench.js','vs/workbench/workbench.desktop.main.css','vs/workbench/workbench.desktop.main.js'];
const tags=[],result={}; const clean=x=>String(x||'').replaceAll('\\','/');
try {
const exe=clean(process.execPath);result.standardMacExecutablePath=exe.endsWith('/Visual Studio Code.app/Contents/MacOS/Code');
const given=clean(process.argv[2]);if(!given.endsWith('/Visual Studio Code.app/Contents/Resources/app/out'))throw Error('fixture-root');
if(!result.standardMacExecutablePath)throw Error('unexpected-executable-location');
const root=path.resolve(path.dirname(exe),'../Resources/app/out');
const base=pathToFileURL(path.join(root,names[0]));
const refsByName={};for(const name of names){
 const plain=path.join(root,name),u=pathToFileURL(plain);
 const throughPath=fs.readFileSync(plain),throughURL=fs.readFileSync(u);
 const expected=process.argv[3+names.indexOf(name)];
 refsByName[name]=u;
 tags.push({file:path.basename(name),bytes:throughURL.length,absoluteURLRoundTrips:path.resolve(fileURLToPath(u))===path.resolve(plain),pathMatchesFileURL:throughURL.equals(throughPath),publisherBytesMatch:createHash('sha256').update(throughURL).digest('hex')===expected});
}
const html=fs.readFileSync(base,'utf8'),src=(html.match(/<script\s+[^>]*src="([^"]+)"/i)||[])[1],css=(html.match(/<link\s+[^>]*href="([^"]+)"/i)||[])[1];
if(!src||!css)throw Error('markup');
const a=new URL(src,base),b=new URL(css,base);
result.workbenchEntryRelativeScript=a.href===refsByName[names[1]].href&&fs.statSync(a).isFile();
result.workbenchEntryRelativeCss=b.href===refsByName[names[2]].href&&fs.statSync(b).isFile();result.resources=tags;
result.passed=tags.length===4&&tags.every(x=>x.absoluteURLRoundTrips&&x.pathMatchesFileURL&&x.publisherBytesMatch)&&result.workbenchEntryRelativeScript&&result.workbenchEntryRelativeCss;
}catch(e){result.errorCode=e.code||e.name;result.safeStage=tags.length;result.passed=false;}
console.log('SCION_PUBLIC_WORKBENCH_FILE_URL '+JSON.stringify(result));if(!result.passed)process.exitCode=1;
