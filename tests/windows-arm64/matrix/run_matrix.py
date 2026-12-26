#!/usr/bin/env python3
"""Native ARM64 assertion matrix. Rebuilds existing regression fixtures against a verified Scion kit.
Only generated source, objects, binaries and logs go to the separate output directory.
Counts distinct observed source assertion expressions, not repeated loop iterations.
"""
import argparse, hashlib, json, os, re, shutil, struct, subprocess, sys, time
from pathlib import Path

BASE = '6a37919faa4191fdb311397565de1967718cfebc'
RUNTIME_LIBS = ('Foundation.dylib','libScionBundle.dylib','libScionCF.dylib','libScionPorts.dylib','libScionRunLoop.dylib','libScionZones.dylib','libSystem.B.dylib','libc++.1.dylib','libobjc.A.dylib')
RUNTIME_REQUIRED = {'scion.exe', *('lib/'+n for n in RUNTIME_LIBS)}
# suite, existing source, flags kind, supplemental guest libs, output marker, args, timeout
SUITES = [
 ('atomics','tests/c/atomics.c','c',[],r'ATOMICS OK',[],30),
 ('signal_self','tests/windows-arm64/signal_self.c','c',[],r'SELF SIGNAL OK:.*CROSS THREAD SIGNAL LIMIT: ENOTSUP',[],30),
 ('local_socket','tests/windows-arm64/local_socket.c','c',[],r'PRIVATE DIRECTORY OK.*LOCAL SOCKET OK',[],30),
 ('pages','tests/windows-arm64/pages.c','pages',[],r'PAGES OK:',[],60),
 ('memory','tests/windows-arm64/memory.c','memory',['libScionPorts.dylib'],r'MEMORY OK: 64 live alias cycles',[],60),
 ('runtime','tests/objc/runtime.m','objc',['libobjc.A.dylib'],r'all OK',[],60),
 ('foundation','tests/objc/foundation.m','arc',['Foundation.dylib','libobjc.A.dylib'],r'FOUNDATION OK',[],120),
 ('foundation2','tests/objc/foundation2.m','arc-no-literals',['Foundation.dylib','libobjc.A.dylib'],r'FOUNDATION2 OK',[],120),
 ('regex','tests/objc/regex.m','arc',['Foundation.dylib','libobjc.A.dylib'],r'REGEX OK',[],60),
 ('invocations','tests/objc/invocations.m','arc',['Foundation.dylib','libobjc.A.dylib'],r'INVOCATIONS OK',[],60),
 ('exceptions','tests/objc/exceptions.m','arc',['Foundation.dylib','libobjc.A.dylib'],r'EXCEPTIONS OK',[],120),
 ('ports','compat/arm64-ports/test.c','c',['libScionPorts.dylib'],r'PORTS OK: 8192 lifetimes on 8 threads',[],120),
 ('zones','compat/arm64-zones/test.c','free',['libScionZones.dylib'],r'PASS ARM64 malloc zones:',[],60),
 ('cf','compat/arm64-cf/test.m','free-objc',['libScionCF.dylib','Foundation.dylib','libobjc.A.dylib'],r'PASS ARM64 CF:',[],60),
 ('bundle','compat/arm64-bundle/test.m','free-objc',['libScionBundle.dylib','Foundation.dylib','libobjc.A.dylib'],r'PASS bundle',[],60),
 ('runloop','compat/arm64-runloop/test.m','supp',['libScionRunLoop.dylib','Foundation.dylib','libobjc.A.dylib'],r'SOURCE OK:.*RUNLOOP OK:',[],60),
 ('power','compat/arm64-runloop/power-test.m','supp',['libScionRunLoop.dylib','Foundation.dylib','libobjc.A.dylib'],r'POWER REGISTER OK:',[],60),
 ('power_events','compat/arm64-runloop/power-test.m','power-events',['libScionRunLoop.dylib','Foundation.dylib','libobjc.A.dylib'],r'POWER EVENTS OK:',[],60),
 ('machport','compat/arm64-runloop/machport-test.m','supp',['libScionRunLoop.dylib','libScionPorts.dylib','Foundation.dylib','libobjc.A.dylib'],r'CFMACHPORT OK:.*CFMACHPORT LIFETIME OK:',[],60),
]
# No printing/allocation/host calls during a checked expression. Record in a bounded static table;
# dump after ordinary main returns, so checks inside hot loops and allocator tests are not perturbed.
PRELUDE = r'''
#ifdef __cplusplus
extern "C" int printf(const char *, ...);
#else
extern int printf(const char *, ...);
#endif
#define SCION_MATRIX_CAP 16384
struct scion_matrix_record { unsigned line, seen, failed; const char *text; };
static struct scion_matrix_record scion_matrix_records[SCION_MATRIX_CAP];
static unsigned scion_matrix_overflow;
static int scion_matrix_observe(int pass, unsigned line, unsigned id, const char *text) {
    if (id >= SCION_MATRIX_CAP) { __atomic_store_n(&scion_matrix_overflow,1,__ATOMIC_RELAXED); return pass; }
    struct scion_matrix_record *r = &scion_matrix_records[id];
    if (__atomic_fetch_add(&r->seen,1,__ATOMIC_ACQ_REL) == 0) { r->line=line; r->text=text; }
    if (!pass) __atomic_fetch_add(&r->failed,1,__ATOMIC_RELAXED);
    return pass;
}
#define SCION_MATRIX_OBSERVE(v,t) scion_matrix_observe(!!(v),__LINE__,__COUNTER__,(t))
'''

def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()

def patch_source(text, name, relative):
    matches=0
    lines=text.splitlines(keepends=True); i=0
    while i<len(lines):
        m=re.match(r'\s*#define\s+(CHECK|VERIFY|SUCCESS)\((\.\.\.|\w+)\)',lines[i])
        if not m: i+=1; continue
        j=i+1
        while lines[j-1].rstrip('\r\n').endswith('\\') and j<len(lines): j+=1
        block=''.join(lines[i:j]); arg=m.group(2); p='__VA_ARGS__' if arg=='...' else arg
        if m.group(1)=='SUCCESS':
            old='if (kr)'; new=f'if (!SCION_MATRIX_OBSERVE((kr == 0), #{p}))'
        elif f'if (!({p}))' in block:
            old=f'if (!({p}))'; new=f'if (!SCION_MATRIX_OBSERVE(({p}), #{p}))'
        elif f'if ({p})' in block:
            old=f'if ({p})'; new=f'if (SCION_MATRIX_OBSERVE(({p}), #{p}))'
        else: raise ValueError(f'Unsupported {m.group(1)} definition in {relative}')
        if block.count(old)!=1: raise ValueError(f'Nonunique assertion conditional in {relative}')
        lines[i:j]=block.replace(old,new).splitlines(keepends=True); matches+=1; i=j
    text=''.join(lines)
    if name=='runtime':
        pattern=r'^static void check\(const char \*n, int ok\) \{[^\n]*\}'
        m=re.search(pattern,text,re.M)
        if not m:raise ValueError('runtime check helper not found')
        new=m.group().replace('static void check(', 'static void scion_original_check(',1)+'\n#define check(n,ok) scion_original_check((n),SCION_MATRIX_OBSERVE((ok),(n)))'
        line=text.count('\n',0,m.end())+2
        text=text[:m.start()]+new+'\n#line '+str(line)+' "'+relative+'"'+text[m.end():];matches+=1
    if not matches:raise ValueError(f'No assert macro instrumentation in {relative}')
    m=re.search(r'\bint\s+main\s*\(([^)]*)\)',text)
    if not m:raise ValueError(f'No ordinary main in {relative}')
    params=m.group(1).strip(); call='scion_matrix_original_main()' if params in ('','void') else 'scion_matrix_original_main(argc,argv)'
    text=text[:m.start()]+m.group().replace('main','scion_matrix_original_main',1)+text[m.end():]
    # Preserve original source locations with #line, including the runtime helper.
    return PRELUDE+'\n#line 1 "'+relative+'"\n'+text+'\n#line 1 "matrix-wrapper"\n'+f'''
int main(int argc, char **argv) {{
    (void)argc; (void)argv;
    int rc = {call};
    unsigned observed = 0;
    if (__atomic_load_n(&scion_matrix_overflow,__ATOMIC_RELAXED)) {{ printf("SCION_MATRIX_OVERFLOW\\n"); return 125; }}
    for (unsigned id=0; id<SCION_MATRIX_CAP; ++id) {{
        struct scion_matrix_record *r = &scion_matrix_records[id];
        unsigned seen=__atomic_load_n(&r->seen,__ATOMIC_ACQUIRE);
        if (seen) {{
            ++observed;
            printf("SCION_ASSERT\\t{name}\\t%u\\t%u\\t%u\\t%u\\t%s\\n",r->line,id,seen,__atomic_load_n(&r->failed,__ATOMIC_RELAXED),r->text);
        }}
    }}
    printf("SCION_MATRIX_END\\t{name}\\t%u\\t%d\\n",observed,rc);
    return rc;
}}
'''

def compile_suite(spec, repo, out, tool, runtime):
    name, rel, kind, libs, regex, args, timeout=spec
    orig=repo/rel; generated=out/'generated'/f'{name}{orig.suffix}'; generated.write_text(patch_source(orig.read_text(encoding='utf-8-sig'),name,rel), encoding='utf-8')
    obj=out/'objects'/f'{name}.o'; fixture=runtime/'fixtures'/name
    flags=['--no-default-config','-target','arm64-apple-macos11','-isystem',str(repo/'sdk/include'),'-O2','-fblocks','-I',str(orig.parent)]
    if kind.startswith('free'): flags+=['-ffreestanding','-fno-stack-protector','-fno-builtin']
    else: flags+=['-isysroot',str(repo/'sdk/darwin')]
    if orig.suffix=='.m':
        flags+=['-fobjc-runtime=macosx-11','-fobjc-exceptions','-fconstant-cfstrings','-Wno-objc-property-no-attribute','-Wno-protocol']
        if kind in ('free-objc','supp','power-events'): flags+=['-fno-objc-arc','-funwind-tables','-fno-objc-constant-literals']
        else: flags+=['-fobjc-arc']
        if kind=='arc-no-literals':flags+=['-fno-objc-constant-literals']
    if kind=='power-events':flags+=['-DSCION_POWER_EVENTS']
    cp=subprocess.run([str(tool/'clang.exe'),*flags,'-c',str(generated),'-o',str(obj)],capture_output=True,timeout=120,creationflags=subprocess.CREATE_NO_WINDOW)
    (out/'build-logs'/f'{name}.compile.txt').write_bytes(cp.stdout+cp.stderr)
    if cp.returncode:return None, f'compile failed ({cp.returncode})'
    link=['-flavor','darwin','-arch','arm64','-platform_version','macos','11.0','11.0','-o',str(fixture),str(obj)]
    if kind in ('pages','memory'):link+=['-U','_mach_make_memory_entry_64','-U','_mach_vm_map']
    if kind=='memory':link+=['-U','_vm_map']
    if kind=='power-events':link+=['-export_dynamic']
    link += [str(runtime/'lib'/x) for x in libs]+[str(runtime/'lib/libSystem.B.dylib')]
    cp=subprocess.run([str(tool/'ld.lld.exe'),*link],capture_output=True,timeout=120,creationflags=subprocess.CREATE_NO_WINDOW)
    (out/'build-logs'/f'{name}.link.txt').write_bytes(cp.stdout+cp.stderr)
    if cp.returncode:return None,f'link failed ({cp.returncode})'
    b=fixture.read_bytes(); assert struct.unpack_from('<II',b)==(0xfeedfacf,0x0100000c)
    return fixture,None

def verify_kit(kit, manifest_path, runtime_commit):
    m=json.loads(manifest_path.read_text(encoding='utf-8-sig'))
    if m['local_integration_commit']!=runtime_commit:raise ValueError('Runtime manifest commit differs from declared runtime commit')
    names={b['path'] for b in m['binaries']}
    if not RUNTIME_REQUIRED <= names:raise ValueError('Runtime manifest misses required host/guest libraries')
    for b in m['binaries']:
        path=(kit/b['path']).resolve()
        if not path.is_relative_to(kit) or digest(path)!=b['sha256']:raise ValueError('Binary hash mismatch: '+b['path'])
    host=(kit/'scion.exe').read_bytes(); off=struct.unpack_from('<I',host,60)[0]
    if host[off:off+4]!=b'PE\0\0' or struct.unpack_from('<H',host,off+4)[0]!=0xaa64:raise ValueError('Not an ARM64 PE host')
    for name in RUNTIME_LIBS:
        if struct.unpack_from('<II',(kit/'lib'/name).read_bytes())!=(0xfeedfacf,0x0100000c):raise ValueError('Not an ARM64 guest dylib: '+name)
    return m

def run_suite(spec, fixture, out, runtime):
    name,rel,kind,libs,regex,argv,timeout=spec
    scratch=out/'scratch'/name;scratch.mkdir()
    win=os.environ.get('SystemRoot',r'C:\Windows');env={'SystemRoot':win,'windir':win,'PATH':str(Path(win)/'System32'),'SCION_ARCH':'arm64','SCION_TRACE':'1'}
    env.update({k:str(scratch) for k in ['LOCALAPPDATA','APPDATA','USERPROFILE','TEMP','TMP']})
    start=time.monotonic(); timed=False; rc=None; error=''
    try:
        p=subprocess.run([str(runtime/'scion.exe'),str(fixture),*argv],cwd=scratch,env=env,capture_output=True,timeout=timeout,creationflags=subprocess.CREATE_NO_WINDOW); rc=p.returncode; stdout=p.stdout;stderr=p.stderr
    except subprocess.TimeoutExpired as e:
        stdout=e.stdout or b'';stderr=e.stderr or b'';timed=True;error='timeout'
    except OSError as e:
        stdout=b'';stderr=b'';error=type(e).__name__
    (out/'logs'/f'{name}.stdout.txt').write_bytes(stdout);(out/'logs'/f'{name}.stderr.txt').write_bytes(stderr)
    s=stdout.decode('utf-8',errors='replace');e=stderr.decode('utf-8',errors='replace'); records=[];end=None
    for line in s.splitlines():
        if line.startswith('SCION_ASSERT\t'):
            tag,suite,lin,ident,seen,failed,expr=line.split('\t',6); assert suite==name
            records.append({'source':rel,'line':int(lin),'callsite':int(ident),'observations':int(seen),'failures':int(failed),'expression':expr})
        elif line.startswith('SCION_MATRIX_END\t'):
            _,suite,count,ret=line.split('\t');assert suite==name;end=(int(count),int(ret))
    trace='native arm64 direct execution' in e.lower()
    complete=end==(len(records),rc) and bool(records) and len({x['callsite'] for x in records})==len(records)
    success=not timed and not error and rc==0 and trace and bool(re.search(regex,s,re.S)) and complete and all(x['failures']==0 for x in records)
    return {'name':name,'source':rel,'status':'PASS' if success else ('TIMEOUT' if timed else 'FAIL'),'exit':rc,'nativeTrace':trace,'expectedMarkerMatched':bool(re.search(regex,s,re.S)),'completeAssertionDump':complete,'milliseconds':int((time.monotonic()-start)*1000),'processError':error,'assertions':records,'fixtureSHA256':digest(fixture)}

def summarize(rows):
    unique={}
    for row in rows:
        for r in row.get('assertions',[]):
            # Count exact normalized expression once per source file, even if used several
            # times, exercised in a loop, or compiled in two power modes.
            key=(r['source'],' '.join(r['expression'].split()))
            v=unique.setdefault(key,{'source':key[0],'expression':key[1],'sites':[],'observations':0,'failures':0,'allSuitesPassed':True})
            v['sites'].append({'suite':row['name'],'line':r['line'],'callsite':r['callsite']});v['observations']+=r['observations'];v['failures']+=r['failures'];v['allSuitesPassed'] &= row['status']=='PASS'
    passed=sum(x['failures']==0 and x['allSuitesPassed'] for x in unique.values());failed=sum(x['failures']>0 for x in unique.values());notcredited=len(unique)-passed-failed
    return {'uniqueObservedAssertions':len(unique),'uniquePassedAssertions':passed,'uniqueFailedAssertions':failed,'notCreditedFromIncompleteSuites':notcredited,'assertionEvaluationsNotCountedAsCases':sum(x['observations'] for x in unique.values()),'suitesPassed':sum(r['status']=='PASS' for r in rows),'suitesTotal':len(rows),'uniqueAssertions':list(unique.values())}

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--repo',type=Path,required=True);ap.add_argument('--kit',type=Path,required=True);ap.add_argument('--llvm-bin',type=Path,required=True);ap.add_argument('--out',type=Path,required=True);ap.add_argument('--only',default='');ap.add_argument('--manifest',type=Path);ap.add_argument('--runtime-commit',default=BASE);ns=ap.parse_args()
    if os.name!='nt':raise SystemExit('Native Windows is required')
    repo,kit,tool,out=[x.resolve() for x in (ns.repo,ns.kit,ns.llvm_bin,ns.out)];assert (repo/'tests/windows-arm64/matrix').is_dir();assert not out.is_relative_to(repo);assert not out.exists();assert (tool/'clang.exe').is_file()
    manifest_path=ns.manifest.resolve() if ns.manifest else (kit/'MANIFEST.json' if (kit/'MANIFEST.json').is_file() else Path(__file__).with_name('reference-runtime.json'));m=verify_kit(kit,manifest_path,ns.runtime_commit);out.mkdir(parents=True);runtime=out/'runtime'
    for n in ['generated','objects','build-logs','logs','scratch','runtime/fixtures']:(out/n).mkdir(parents=True)
    shutil.copy2(kit/'scion.exe',runtime/'scion.exe');(runtime/'lib').mkdir()
    for name in RUNTIME_LIBS:shutil.copy2(kit/'lib'/name,runtime/'lib'/name)
    specs=[x for x in SUITES if not ns.only or x[0] in ns.only.split(',')]
    if not specs:raise SystemExit('No selected matrix suites')
    head=subprocess.check_output(['git','-C',str(repo),'rev-parse','HEAD'],text=True).strip(); dirty=bool(subprocess.check_output(['git','-C',str(repo),'status','--porcelain'],text=True).strip()); rows=[]
    for spec in specs:
        try:
            f,err=compile_suite(spec,repo,out,tool,runtime)
            r=run_suite(spec,f,out,runtime) if f else {'name':spec[0],'source':spec[1],'status':'BUILD_FAIL','error':err,'assertions':[]}
        except (ValueError,AssertionError,subprocess.TimeoutExpired) as exc:r={'name':spec[0],'source':spec[1],'status':'BUILD_FAIL','error':str(exc),'assertions':[]}
        rows.append(r);print(f"{r['status']:10} {spec[0]:20} {len(r.get('assertions',[])):4} observed callsites",flush=True)
        summary=summarize(rows); (out/'matrix-results.json').write_text(json.dumps({'runtimeCommit':ns.runtime_commit,'testSourceHead':head,'sourceDirty':dirty,'hostSHA256':digest(runtime/'scion.exe'),'availableKitBinaries':len(m['binaries']),'suites':rows,'summary':summary},indent=2),encoding='utf-8')
    print(json.dumps({k:v for k,v in summary.items() if k!='uniqueAssertions'},indent=2),flush=True)
    return 0 if summary['suitesPassed']==len(rows) else 1
if __name__=='__main__': sys.exit(main())