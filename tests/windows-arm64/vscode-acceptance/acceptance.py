#!/usr/bin/env python3
"""Public-UI acceptance ledger for the official macOS ARM64 VS Code through Scion.
No launch, desktop capture, debugger, input injection, or settings changes."""
import argparse, ctypes, datetime as dt, hashlib, json, os, re, struct, sys, uuid
from pathlib import Path

CASES = {
 'dmg-source':'Verified original DMG and direct ARM64 entry point',
 'window':'Visible Scion-owned Visual Studio Code title window',
 'workbench':'Genuine nonblank editor, Explorer and visible synthetic text',
 'secondary':'Open second synthetic file and read its text',
 'selection-menu':'Select target text and open Command Palette through ordinary UI',
 'save':'Replace intended line only and Save, verify actual disk content',
 'resize-before':'Record actual window bounds before resizing',
 'resize-after':'Resize window and verify updated bounds and visible saved text',
 'language-feature':'Built-in JavaScript support: Go to Symbol in Editor',
 'terminal':'Integrated terminal: harmless local echo output',
 'close':'Quit via normal app UI without forced termination',
 'native-trace':'Actual GUI launch native trace and clean exit result',
 'reopen':'Reopen and read saved text in genuine editor',
}
LIVE = set(CASES)-{'dmg-source','close','native-trace'}
MANUAL = {'workbench','secondary','selection-menu','save','resize-after','language-feature','terminal','close','reopen'}

def stamp(): return dt.datetime.now(dt.timezone.utc).isoformat()
def digest(path):
    h=hashlib.sha256()
    with path.open('rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''): h.update(b)
    return h.hexdigest()
def pe_arm64(path):
    with path.open('rb') as f:
        if f.read(2)!=b'MZ': return False
        f.seek(0x3c); b=f.read(4)
        if len(b)!=4: return False
        off=struct.unpack('<I',b)[0]
        if off>path.stat().st_size-6:return False
        f.seek(off);return f.read(6)==b'PE\0\0\x64\xaa'
def fixtures(n):
    return {'initial':f'SCION_WORKBENCH_{n}\nKeep this line.\nselect_{n}\nDo not change this line.\n',
            'edited':f'SCION_WORKBENCH_{n}\nKeep this line.\nedited_{n}\nDo not change this line.\n',
            'secondary':f'SCION_SECONDARY_{n}\n',
            'js':f'function scionProof_{n}() {{\n  return 42;\n}}\n'}
def under(run,path,limit=64*1024*1024,launch=False):
    p=Path(path);p=(p if p.is_absolute() else run/p).resolve(strict=True)
    if not p.is_relative_to((run/'launch' if launch else run).resolve()) or not p.is_file() or p.stat().st_size>limit:
        raise ValueError('Evidence must be a bounded file inside this acceptance run')
    return p
def read_json(p):return json.loads(p.read_text(encoding='utf-8-sig'))
def write_json(p,v):
    with p.open('x',encoding='utf-8',newline='\n') as f:json.dump(v,f,indent=2);f.write('\n')
def init(a):
    dmg=Path(a.dmg).resolve(strict=True);scion=Path(a.scion).resolve(strict=True)
    if dmg.suffix.lower()!='.dmg' or not re.fullmatch('[0-9a-fA-F]{64}',a.sha256) or digest(dmg)!=a.sha256.lower():
        raise ValueError('Original DMG SHA-256 mismatch')
    if not pe_arm64(scion):raise ValueError('Expected native ARM64 Scion executable')
    if not re.fullmatch(r'\d+\.\d+\.\d+',a.version) or not re.fullmatch('[0-9a-fA-F]{40}',a.commit):raise ValueError('Explicit publisher version and commit required')
    n=uuid.uuid4().hex[:12];run=Path(a.out).resolve()/('vscode-ui-'+n)
    run.mkdir(parents=True,exist_ok=False);(run/'workspace').mkdir();(run/'launch').mkdir()
    f=fixtures(n)
    for name,k in [('fixture.txt','initial'),('secondary.txt','secondary'),('sample.js','js')]:
        (run/'workspace'/name).write_bytes(f[k].encode())
    m={'schema':1,'nonce':n,'created_utc':stamp(),'dmg_hash':a.sha256.lower(),'host_hash':digest(scion),'version':a.version,'commit':a.commit.lower(),'cases':CASES}
    write_json(run/'manifest.json',m);(run/'observations.jsonl').touch(exist_ok=False)
    print(json.dumps({'run':str(run),'workspace':str(run/'workspace'),'launch_logs':str(run/'launch'),'nonce':n,'cases':CASES},indent=2))
def load(path):
    run=Path(path).resolve(strict=True);m=read_json(under(run,'manifest.json',65536))
    if m.get('schema')!=1 or m.get('cases')!=CASES or not re.fullmatch('[a-f0-9]{12}',m.get('nonce','')):raise ValueError('Wrong manifest schema')
    events=[json.loads(x) for x in under(run,'observations.jsonl',2*1024*1024).read_text(encoding='utf-8').splitlines()]
    if any(e.get('case') not in CASES or e.get('outcome') not in ['PASS','FAIL','BLOCKED'] for e in events):raise ValueError('Invalid observation record')
    return run,m,events
def files_ok(run,n,edited):
    f=fixtures(n)
    try:
        return all(under(run,'workspace/'+name,4096).read_bytes().decode('utf-8').replace('\r\n','\n')==f[k] for name,k in [('fixture.txt','edited' if edited else 'initial'),('secondary.txt','secondary'),('sample.js','js')])
    except (OSError,ValueError,UnicodeError):return False
def source_ok(run,m,path):
    j=read_json(under(run,path,1024*1024,True))
    return all(j.get(k) is True for k in ('passed','direct_arm64','macho_arm64','metadata_matches')) and j.get('expected_version')==m['version'] and j.get('expected_commit','').lower()==m['commit'] and j.get('dmg_sha256','').lower()==m['dmg_hash'] and j.get('host_sha256','').lower()==m['host_hash']
def gui_ok(run,m,trace,result):
    native=visible=False
    with under(run,trace,launch=True).open(encoding='utf-8',errors='replace') as f:
        for line in f:
            if 'native ARM64 direct execution:' in line and 'visual studio code.app' in line.lower() and re.search(r'[\\/]Contents[\\/]MacOS[\\/]Code(?:\s|$|["\'])',line,re.I):native=True
            if re.search(r'\[scion\] window visibility id=\d+ shown=1(?:\s|$)',line):visible=True
    j=read_json(under(run,result,4*1024*1024,True))
    return native and visible and j.get('direct_arm64') is True and j.get('timed_out') is False and j.get('exit_code')==0 and j.get('host_sha256','').lower()==m['host_hash'] and not j.get('fatal') and not j.get('renderer_losses')
def windows():
    if os.name!='nt':raise ValueError('Native window observation needs Windows ARM64')
    from ctypes import wintypes as w
    c=ctypes;k=c.WinDLL('kernel32',use_last_error=True);u=c.WinDLL('user32',use_last_error=True)
    k.GetCurrentProcess.restype=w.HANDLE
    k.IsWow64Process2.argtypes=[w.HANDLE,c.POINTER(w.USHORT),c.POINTER(w.USHORT)];k.IsWow64Process2.restype=w.BOOL
    pm,nm=w.USHORT(),w.USHORT()
    if not k.IsWow64Process2(k.GetCurrentProcess(),c.byref(pm),c.byref(nm)) or nm.value!=0xaa64:raise ValueError('Not Windows ARM64')
    k.OpenProcess.argtypes=[w.DWORD,w.BOOL,w.DWORD];k.OpenProcess.restype=w.HANDLE
    k.CloseHandle.argtypes=[w.HANDLE];k.CloseHandle.restype=w.BOOL
    k.QueryFullProcessImageNameW.argtypes=[w.HANDLE,w.DWORD,w.LPWSTR,c.POINTER(w.DWORD)];k.QueryFullProcessImageNameW.restype=w.BOOL
    k.GetProcessTimes.argtypes=[w.HANDLE]+[c.POINTER(w.FILETIME)]*4;k.GetProcessTimes.restype=w.BOOL
    u.GetWindowThreadProcessId.argtypes=[w.HWND,c.POINTER(w.DWORD)];u.GetWindowThreadProcessId.restype=w.DWORD
    u.IsWindowVisible.argtypes=[w.HWND];u.IsWindowVisible.restype=w.BOOL
    u.GetWindowTextLengthW.argtypes=[w.HWND];u.GetWindowTextLengthW.restype=c.c_int
    u.GetWindowTextW.argtypes=[w.HWND,w.LPWSTR,c.c_int];u.GetWindowTextW.restype=c.c_int
    u.GetWindowRect.argtypes=[w.HWND,c.POINTER(w.RECT)];u.GetWindowRect.restype=w.BOOL
    return c,w,k,u
def owner_visible(u,w,c,h,pid):
    owner=w.DWORD()
    return bool(u.GetWindowThreadProcessId(h,c.byref(owner)) and owner.value==pid and u.IsWindowVisible(h))
def observe(pid,hwnd,m):
    if not isinstance(pid,int) or pid<=0:raise ValueError('Explicit isolated app PID required')
    c,w,k,u=windows();h=k.OpenProcess(0x1000,False,pid) # query-limited only
    if not h:raise ValueError('Test process absent or inaccessible')
    try:
        sz=w.DWORD(32768);name=c.create_unicode_buffer(sz.value)
        if not k.QueryFullProcessImageNameW(h,0,name,c.byref(sz)):raise ValueError('Cannot verify process image')
        p=Path(name.value)
        if not pe_arm64(p) or digest(p)!=m['host_hash']:raise ValueError('Not selected Scion build')
        t=[w.FILETIME() for _ in range(4)]
        if not k.GetProcessTimes(h,*[c.byref(x) for x in t]):raise ValueError('Cannot verify process age')
        created=dt.datetime.fromtimestamp((((t[0].dwHighDateTime<<32)|t[0].dwLowDateTime)-116444736000000000)/1e7,dt.timezone.utc)
        if created<dt.datetime.fromisoformat(m['created_utc']):raise ValueError('Test process predates run; do not select existing editor')
    finally:k.CloseHandle(h)
    def select(handle):
        if not owner_visible(u,w,c,handle,pid):return None
        count=u.GetWindowTextLengthW(handle)
        if not 0<count<1024:return None
        title=c.create_unicode_buffer(count+1);u.GetWindowTextW(handle,title,count+1)
        if 'visual studio code' not in title.value.lower():return None
        rect=w.RECT()
        if not u.GetWindowRect(handle,c.byref(rect)):return None
        return {'pid':pid,'hwnd':int(handle),'width':rect.right-rect.left,'height':rect.bottom-rect.top,
                'title_is_vscode':True,'created':created.isoformat(),'host_hash':m['host_hash']}
    if hwnd is not None:matches=[v for v in [select(hwnd)] if v]
    else:
        matches=[];cb_type=c.WINFUNCTYPE(w.BOOL,w.HWND,w.LPARAM)
        @cb_type
        def cb(handle,_):
            v=select(handle)
            if v:matches.append(v)
            return True
        u.EnumWindows.argtypes=[cb_type,w.LPARAM];u.EnumWindows.restype=w.BOOL
        if not u.EnumWindows(cb,0):raise ValueError('Cannot enumerate target windows')
    if len(matches)!=1 or min(matches[0]['width'],matches[0]['height'])<100:raise ValueError('Expected exactly one real title window; use --hwnd if multiple')
    return matches[0]
def gone(s):
    c,w,_,u=windows();return not owner_visible(u,w,c,s['hwnd'],s['pid'])
def latest(events):return {e['case']:e for e in events}
def record(a):
    run,m,es=load(a.run);prev=latest(es);n=m['nonce'];case=a.case
    e={'case':case,'outcome':a.outcome.upper(),'utc':stamp(),'reason':(a.note or '')[:400]}
    if a.outcome!='pass':
        if not e['reason']:raise ValueError('Reason required for FAIL/BLOCKED')
    else:
        if any(prev.get(k,{}).get('outcome')!='PASS' for k in list(CASES)[:list(CASES).index(case)]):raise ValueError('Preceding cases must PASS')
        expected={'workbench':f'SCION_WORKBENCH_{n}','secondary':f'SCION_SECONDARY_{n}','selection-menu':f'select_{n}','save':f'edited_{n}','resize-after':f'edited_{n}','language-feature':f'scionProof_{n}','terminal':f'SCION_TERMINAL_{n}','reopen':f'edited_{n}'}
        if case in MANUAL and not a.attest:raise ValueError('Visual/operator attestation required')
        if case in expected and a.seen!=expected[case]:raise ValueError('Read the exact visible synthetic marker')
        if case in LIVE:
            e['window']=observe(a.pid,a.hwnd,m)
            if case not in ('window','reopen') and any(e['window'][k]!=prev['window']['window'][k] for k in ('pid','hwnd','created')):raise ValueError('Different editor process/window')
        if case=='dmg-source':
            if not a.evidence or not source_ok(run,m,a.evidence):raise ValueError('Missing or mismatched original DMG source evidence')
            e['evidence']=str(under(run,a.evidence,launch=True).relative_to(run))
        elif case=='window':
            if not a.launch_kind:raise ValueError('Declare direct DMG or verified staged app')
            e['launch_kind_operator']=a.launch_kind
        elif case in ('workbench','secondary','selection-menu'):
            if not files_ok(run,n,False):raise ValueError('Unexpected file changes before Save')
        elif case in ('save','resize-after','reopen'):
            if not files_ok(run,n,True):raise ValueError('Expected exact edit and unchanged companions not found on disk')
            if case=='resize-after':
                old=prev['resize-before']['window'];new=e['window']
                if max(abs(old['width']-new['width']),abs(old['height']-new['height']))<40:raise ValueError('No significant actual resize')
        elif case=='close':
            if not gone(prev['window']['window']):raise ValueError('Test window still visible')
        elif case=='native-trace':
            if not a.evidence or not a.launch_result or not gui_ok(run,m,a.evidence,a.launch_result):raise ValueError('GUI native trace and clean untimed exit missing')
            e['evidence']=str(under(run,a.evidence,launch=True).relative_to(run));e['launch_result']=str(under(run,a.launch_result,launch=True).relative_to(run))
        if case in MANUAL:e['operator_confirmed']=True
        if case in expected:e['marker_matched']=True
    with under(run,'observations.jsonl',2*1024*1024).open('a',encoding='utf-8',newline='\n') as f:f.write(json.dumps(e)+'\n')
    print(json.dumps(e,indent=2))
def audit(a):
    run,m,es=load(a.run);prev=latest(es);seq={e['case']:i for i,e in enumerate(es)}
    rows=[];last=-1
    for case,description in CASES.items():
        e=prev.get(case,{});status=e.get('outcome','NOT_RUN')
        if status=='PASS':
            if seq[case]<last:status='STALE'
            elif case in MANUAL and (e.get('operator_confirmed') is not True or (case!='close' and e.get('marker_matched') is not True)):status='INVALID'
            elif case in LIVE and (e.get('window',{}).get('title_is_vscode') is not True or e['window'].get('host_hash')!=m['host_hash']):status='INVALID'
            elif case in ('dmg-source','native-trace'):
                try:good=source_ok(run,m,e['evidence']) if case=='dmg-source' else gui_ok(run,m,e['evidence'],e['launch_result'])
                except (ValueError,OSError,KeyError):good=False
                if not good:status='INVALID'
        last=max(last,seq.get(case,-1));rows.append({'case':case,'description':description,'status':status,'reason':e.get('reason','')})
    final=files_ok(run,m['nonce'],True);passed=final and all(r['status']=='PASS' for r in rows)
    report={'schema':1,'nonce':m['nonce'],'utc':stamp(),'version':m['version'],'commit':m['commit'],'dmg_sha256':m['dmg_hash'],'host_sha256':m['host_hash'],'required_cases':len(rows),'passed':sum(r['status']=='PASS' for r in rows),'core_acceptance_pass':passed,'final_file_state_matched':final,'launch_kind_operator':prev.get('window',{}).get('launch_kind_operator'),'scope':'Core observed workflow only; not all features or extensions; launch kind is operator-reported.','cases':rows}
    path=run/('acceptance-result-'+uuid.uuid4().hex[:8]+'.json');write_json(path,report);print(json.dumps(report,indent=2));print('Report:',path,file=sys.stderr)
    return 0 if passed else 1
def main():
    p=argparse.ArgumentParser(description=__doc__);sub=p.add_subparsers(dest='cmd',required=True)
    x=sub.add_parser('init')
    for k in ('dmg','sha256','version','commit','scion','out'):x.add_argument('--'+k,required=True)
    x=sub.add_parser('record');x.add_argument('--run',required=True);x.add_argument('--case',choices=CASES,required=True);x.add_argument('--outcome',choices=('pass','fail','blocked'),required=True)
    for k in ('note','seen','evidence','launch-result'):x.add_argument('--'+k)
    x.add_argument('--pid',type=int);x.add_argument('--hwnd',type=lambda s:int(s,0));x.add_argument('--attest',action='store_true');x.add_argument('--launch-kind',choices=('direct-dmg','staged-official-app'))
    x=sub.add_parser('observe');x.add_argument('--run',required=True);x.add_argument('--pid',type=int,required=True);x.add_argument('--hwnd',type=lambda s:int(s,0))
    x=sub.add_parser('audit');x.add_argument('--run',required=True)
    a=p.parse_args()
    try:
        if a.cmd=='init':init(a)
        elif a.cmd=='record':record(a)
        elif a.cmd=='observe':print(json.dumps(observe(a.pid,a.hwnd,load(a.run)[1]),indent=2))
        else:return audit(a)
        return 0
    except (ValueError,OSError,KeyError,TypeError) as e:print('Not recorded:',e,file=sys.stderr);return 2
if __name__=='__main__':sys.exit(main())
