"""Project-local ordinary guest ARM64 compatibility rebuild. Uses only public pinned LLVM unwind sources, original Scion source and hash-verified baseline. The host is unchanged."""
from pathlib import Path
import argparse,hashlib,shutil,subprocess,json
from concurrent.futures import ThreadPoolExecutor
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--repo',type=Path,default=Path(__file__).resolve().parents[1])
parser.add_argument('--baseline',type=Path,required=True,help='trusted Windows ARM64 native runtime directory containing scion.exe and lib/')
parser.add_argument('--baseline-host-sha256',required=True)
parser.add_argument('--baseline-appkit-sha256',required=True)
parser.add_argument('--llvm',type=Path,required=True,help='path to native LLVM-MinGW distribution')
parser.add_argument('--unwind-archive',type=Path,required=True,help='upstream libunwind-18.1.8.src.tar.xz')
parser.add_argument('--out',type=Path,required=True,help='a new, separate build directory')
ns=parser.parse_args()
repo,base,out=map(Path.resolve,(ns.repo,ns.baseline,ns.out))
archive=ns.unwind_archive.resolve(); tool=ns.llvm.resolve()
if out.exists():parser.error('--out must be a new directory; never overwrite an earlier runtime')
if repo==out or base==out or any(x in out.parents for x in (base,tool)):parser.error('choose a separate output directory')
lib=out/'lib';obj=out/'objects';logs=out/'build-logs'
for p in (lib,obj,logs): p.mkdir(exist_ok=True,parents=True)
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
if sha(base/'scion.exe')!=ns.baseline_host_sha256.lower(): parser.error('unexpected baseline host')
if sha(base/'lib/AppKit.dylib')!=ns.baseline_appkit_sha256.lower(): parser.error('unexpected baseline AppKit')
b=tool/'bin'; cc=b/'clang.exe'; cxx=b/'clang++.exe'; ld=b/'ld.lld.exe'
if not all(x.is_file() for x in (cc,cxx,ld)): parser.error('expected native LLVM-MinGW clang, clang++ and ld.lld')
sdk=repo/'sdk/darwin'; sin=repo/'sdk/include'; src=repo/'src'; uw=out/'libunwind-18.1.8.src'
import tarfile
if sha(archive)!='c31577d16978b0da0e472ef751f74893a5b459a7ea4a383b75f7ab93cf1e6877':parser.error('unexpected upstream unwind archive digest')
with tarfile.open(archive) as t:
 if not all((f.name=='libunwind-18.1.8.src' or f.name.startswith('libunwind-18.1.8.src/')) and '..' not in Path(f.name).parts and (f.isdir() or f.isfile()) for f in t.getmembers()):parser.error('unexpected archive layout')
 t.extractall(out,filter='data')
def run(tag,args,cwd=src):
 r=subprocess.run(list(map(str,args)),cwd=cwd,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,timeout=90,creationflags=subprocess.CREATE_NO_WINDOW)
 (logs/(tag+'.txt')).write_bytes(r.stdout)
 if r.returncode: raise RuntimeError(tag+': '+r.stdout.decode(errors='replace')[-1300:])
 return r
flags=['--no-default-config','-target','arm64-apple-macos11','-O2','-fno-stack-protector']
def objs(items):
 def one(spec):
  tag,compiler,source,sw=spec;p=obj/(tag+'.o')
  run(tag,[compiler,*flags,*sw,'-c',source,'-o',p]);return p
 with ThreadPoolExecutor(max_workers=2) as ex: return list(ex.map(one,items))
def dylib(name,inst,objects,extra):
 dest=lib/(name+'.dylib');new=obj/(name+'.dylib')
 run('link-'+name,[ld,'-flavor','darwin','-dylib','-arch','arm64','-platform_version','macos','11.0','11.0','-install_name',inst,'-o',new,*objects,*extra]);shutil.copyfile(new,dest)
 print(name,sha(dest),flush=True)
for f in (base/'lib').glob('*.dylib'):
 if f.name not in ['AppKit.dylib','Foundation.dylib','libSystem.B.dylib']:shutil.copyfile(f,lib/f.name)
shutil.copyfile(base/'scion.exe',out/'scion.exe')
items=[]
for name in ['libsystem','dispatch','libc','libc_ext','stubs']:
 sw=['-ffreestanding','-std=c11','-Wno-deprecated-non-prototype'] if name in ('libsystem','dispatch','libc') else ['-isysroot',sdk,'-std=c11','-Wno-deprecated-declarations']
 items.append((name,cc,src/(name+'.c'),sw))
for name in ['libunwind.cpp','UnwindLevel1.c','UnwindLevel1-gcc-ext.c','UnwindRegistersRestore.S','UnwindRegistersSave.S']:
 sw=['-isysroot',sdk,'-funwind-tables','-DNDEBUG','-I',uw/'include']; iscpp=name.endswith('cpp')
 sw+=['-std=c++17','-fno-exceptions','-fno-rtti','-nostdinc++'] if iscpp else ['-std=c11'] if name.endswith('.c') else []
 items.append((name.split('.')[0],cxx if iscpp else cc,uw/'src'/name,sw))
dylib('libSystem.B','/usr/lib/libSystem.B.dylib',objs(items),[])
foundation_flags=['-ffreestanding','-isystem',sin,'-fobjc-runtime=macosx-11','-fno-objc-arc','-fobjc-exceptions','-funwind-tables','-fconstant-cfstrings','-fexceptions','-fno-objc-constant-literals','-Wno-objc-method-access']
foundation_names='NSString collections system regex json runloop extra swift calendar url plist coder cf more kvo eventkit xpc constlit'.split()
dylib('Foundation','/System/Library/Frameworks/Foundation.framework/Versions/A/Foundation',
      objs([('foundation-'+n,cc,src/'foundation'/(n+'.m'),foundation_flags) for n in foundation_names]),
      [lib/'libobjc.A.dylib',lib/'libSystem.B.dylib'])
items=[];of=['-isysroot',sdk,'-isystem',sin,'-fobjc-runtime=macosx-11','-fno-objc-arc','-fobjc-exceptions','-funwind-tables','-fconstant-cfstrings','-fexceptions','-fno-objc-constant-literals','-Wno-deprecated-declarations','-Wno-objc-method-access']
for name in 'access session app assets captions cg cgdraw bundledfont coretext document draw iokit kits layout location lzfse menu misc nib notify spelling opengl statusbar table widgets window'.split():items.append(('appkit-'+name,cc,src/'appkit'/(name+'.m'),of))
items.append(('appkit-opengl-c',cc,src/'opengl.c',['-ffreestanding','-std=c11']))
items.append(('appkit-font-blob',cc,src/'appkit/fonts/blob.s',[]))
dylib('AppKit','/System/Library/Frameworks/AppKit.framework/Versions/C/AppKit',objs(items),['-U','_scion_caption_settings','-U','_scion_spelling',*[lib/x for x in ['Metal.dylib','Foundation.dylib','libobjc.A.dylib','libSystem.B.dylib']]])
manifest={'source':subprocess.check_output(['git','-C',str(repo),'rev-parse','HEAD'],text=True).strip(),'files':{p.name:sha(p) for p in [out/'scion.exe',*lib.glob('*.dylib')]},'compiler':subprocess.check_output([cc,'--version'],text=True).splitlines()[0],'unwind_version':'18.1.8','unwind_archive_sha256':sha(archive),'status':'linked, not runtime verification'}
(out/'BUILD-MANIFEST.json').write_text(json.dumps(manifest,indent=2))
