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
LAUNCH_KINDS = ('direct-dmg', 'staged-official-app')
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
    m={'schema':2,'nonce':n,'created_utc':stamp(),'dmg_hash':a.sha256.lower(),
       'original_dmg_path':str(dmg),'original_dmg_size':dmg.stat().st_size,
       'host_hash':digest(scion),'version':a.version,'commit':a.commit.lower(),'cases':CASES}
    write_json(run/'manifest.json',m);(run/'observations.jsonl').touch(exist_ok=False)
    print(json.dumps({'run':str(run),'workspace':str(run/'workspace'),'launch_logs':str(run/'launch'),'nonce':n,'cases':CASES},indent=2))
def load(path):
    run=Path(path).resolve(strict=True);m=read_json(under(run,'manifest.json',65536))
    if m.get('schema') not in (1,2) or m.get('cases')!=CASES or not re.fullmatch('[a-f0-9]{12}',m.get('nonce','')):raise ValueError('Wrong manifest schema')
    events=[json.loads(x) for x in under(run,'observations.jsonl',2*1024*1024).read_text(encoding='utf-8').splitlines()]
    if any(e.get('case') not in CASES or e.get('outcome') not in ['PASS','FAIL','BLOCKED'] for e in events):raise ValueError('Invalid observation record')
    return run,m,events
def files_ok(run,n,edited):
    f=fixtures(n)
    try:
        return all(under(run,'workspace/'+name,4096).read_bytes().decode('utf-8').replace('\r\n','\n')==f[k] for name,k in [('fixture.txt','edited' if edited else 'initial'),('secondary.txt','secondary'),('sample.js','js')])
    except (OSError,ValueError,UnicodeError):return False
def equal_hex(value, expected):
    return isinstance(value,str) and value.lower()==expected

def source_ok(run,m,path):
    j=read_json(under(run,path,1024*1024,True))
    return (
        isinstance(j,dict)
        and all(j.get(k) is True for k in ('passed','direct_arm64','macho_arm64','metadata_matches'))
        and j.get('timed_out') is False
        and type(j.get('exit_code')) is int and j['exit_code']==0
        and isinstance(j.get('node_version'),str) and bool(re.fullmatch(r'v\d+\.\d+\.\d+',j['node_version']))
        and j.get('expected_version')==m['version']
        and equal_hex(j.get('expected_commit'),m['commit'])
        and equal_hex(j.get('dmg_sha256'),m['dmg_hash'])
        and equal_hex(j.get('host_sha256'),m['host_hash'])
    )

def gui_ok(run,m,trace,result):
    native=visible=False
    with under(run,trace,launch=True).open(encoding='utf-8',errors='replace') as f:
        for line in f:
            if 'native ARM64 direct execution:' in line and 'visual studio code.app' in line.lower() and re.search(r'[\\/]Contents[\\/]MacOS[\\/]Code(?:\s|$|["\'])',line,re.I):native=True
            if re.search(r'\[scion\] window visibility id=\d+ shown=1(?:\s|$)',line):visible=True
    j=read_json(under(run,result,4*1024*1024,True))
    return (
        native and visible and isinstance(j,dict)
        and j.get('direct_arm64') is True and j.get('timed_out') is False
        and type(j.get('exit_code')) is int and j['exit_code']==0
        and equal_hex(j.get('host_sha256'),m['host_hash'])
        and j.get('fatal')==[]
        and type(j.get('renderer_losses')) is int and j['renderer_losses']==0
    )

def pinned_source(m):
    path=m.get('original_dmg_path')
    if m.get('schema')!=2 or not isinstance(path,str) or not Path(path).is_absolute() or Path(path).suffix.lower()!='.dmg':
        raise ValueError('New acceptance run with pinned original DMG required')
    return path

def source_record_ok(run,m,source):
    path=under(run,source['evidence'],1024*1024,True)
    return source.get('outcome')=='PASS' and source_ok(run,m,path) and equal_hex(source.get('evidence_sha256'),digest(path))

def make_direct_receipt(run,m,source,window,trace,raw_result,verify_input=False):
    """Build a receipt from actual launcher output and independent UI observation.

    Does not launch anything, inspect another process, alter launch settings,
    or create provenance from a human's launch-kind declaration alone.
    Current Node and staged GUI launchers are deliberately ineligible.
    """
    source_path=pinned_source(m)
    if not source_record_ok(run,m,source):
        raise ValueError('Verified independent source probe missing or changed')
    if window.get('outcome')!='PASS' or window.get('launch_kind_operator')!='direct-dmg':
        raise ValueError('An observed direct-DMG desktop window is required')
    observed=window['window']
    if observed.get('title_is_vscode') is not True or observed.get('host_hash')!=m['host_hash']:
        raise ValueError('Observed window is not the pinned native host')
    trace=under(run,trace,launch=True)
    raw_result=under(run,raw_result,4*1024*1024,True)
    if not gui_ok(run,m,trace,raw_result):
        raise ValueError('Matching clean native GUI result and visible-window trace required')
    raw=read_json(raw_result)
    if 'direct_dmg_launch' in raw:
        raise ValueError('Expected untouched raw launcher result, not a generated receipt')
    p=raw.get('launch_provenance')
    if not isinstance(p,dict) or type(p.get('schema')) is not int or p['schema']!=1:
        raise ValueError('Trusted launcher did not capture ordinary launch provenance')
    # Only a supported direct desktop launcher may reach this branch. Current
    # standard Node and staged .app launchers identify themselves differently.
    if p.get('launch_kind')!='direct-dmg' or p.get('mode')!='desktop' or p.get('node_mode') is not False:
        raise ValueError('Launcher ran Node or a staged app, not the original DMG in desktop mode')
    # This is an explicit requirement of the trusted launcher's existing
    # workflow, not a permission change or independent security attestation.
    if p.get('supported_isolated_desktop_launch') is not True:
        raise ValueError('Supported direct desktop launch with existing isolation not established')
    if type(p.get('automatic_window_report_seconds')) is not int or p['automatic_window_report_seconds']!=0:
        raise ValueError('Normal desktop launch, not an automatic window-count probe, required')
    args=p.get('arguments')
    invoked=p.get('initial_input_argument')
    if not (isinstance(args,list) and args and all(isinstance(x,str) for x in args)
            and isinstance(invoked,str) and args[0]==invoked
            and os.path.normcase(invoked)==os.path.normcase(source_path)):
        raise ValueError('Actual initial launch argument is not the pinned original DMG')
    if any(x.split('=',1)[0] in ('--version','--help','--list-extensions','--status','--install-extension','--uninstall-extension') for x in args[1:]):
        raise ValueError('CLI-only invocation is not the desktop workflow')
    if not (
        p.get('run_nonce')==m['nonce'] and p.get('verified_before_launch') is True
        and p.get('metadata_matches') is True and p.get('macho_arm64') is True
        and p.get('app_version')==m['version'] and equal_hex(p.get('app_commit'),m['commit'])
        and equal_hex(p.get('dmg_sha256'),m['dmg_hash'])
        and type(m.get('original_dmg_size')) is int and m['original_dmg_size']>0
        and type(p.get('dmg_size')) is int and p['dmg_size']==m['original_dmg_size']
    ):
        raise ValueError('Launch nonce, prelaunch digest, verified app metadata or architecture mismatch')

    pid=p.get('pid')
    if type(pid) is not int or pid<=0 or pid!=observed.get('pid'):
        raise ValueError('Launcher PID does not match the actual observed GUI process')
    created=dt.datetime.fromisoformat(p['process_created_utc'])
    seen=dt.datetime.fromisoformat(observed['created'])
    if created.tzinfo is None or seen.tzinfo is None or abs((created-seen).total_seconds())>0.001:
        raise ValueError('Launcher process creation time does not match the observed GUI process')

    if verify_input:
        # Only read the explicitly pinned original DMG from init, never a path
        # from the launcher result. Its prelaunch hash and current bytes must agree.
        original=Path(source_path).resolve(strict=True)
        if (os.path.normcase(str(original))!=os.path.normcase(source_path)
            or not original.is_file() or original.stat().st_size!=m['original_dmg_size']
            or digest(original)!=m['dmg_hash']):
            raise ValueError('Pinned original DMG is missing, changed or was replaced')
    return {
        'schema':1,'run_nonce':p['run_nonce'],'launch_kind':p['launch_kind'],
        'mode':p['mode'],'node_mode':p['node_mode'],'initial_input_argument':invoked,
        'verified_before_launch':p['verified_before_launch'],'metadata_matches':p['metadata_matches'],
        'macho_arm64':p['macho_arm64'],'app_version':p['app_version'],'app_commit':p['app_commit'],
        'dmg_sha256':p['dmg_sha256'],'dmg_size':p['dmg_size'],'host_sha256':raw['host_sha256'],
        'pid':pid,'process_created_utc':p['process_created_utc'],'gui_trace_sha256':digest(trace),
        'producer_source_result':str(raw_result.relative_to(run)),
        'producer_source_sha256':digest(raw_result)
    }

def produce_direct_receipt(a):
    """Copy the real GUI result with generated receipt; leave raw evidence intact."""
    run,m,events=load(a.run);prev=latest(events)
    if 'native-trace' in prev:
        raise ValueError('Produce before recording native-trace; start a fresh run for different launch evidence')
    raw=under(run,a.launch_result,4*1024*1024,True)
    provenance=make_direct_receipt(run,m,prev.get('dmg-source',{}),prev.get('window',{}),
                                   a.evidence,raw,verify_input=True)
    combined=read_json(raw)
    combined['direct_dmg_launch']=provenance
    output=raw.parent/('gui-result-direct-'+uuid.uuid4().hex[:8]+'.json')
    write_json(output,combined)
    print(json.dumps({'status':'PROVENANCE_GENERATED','result':str(output),
                      'core_ui_pass_not_asserted':True},indent=2))
    return 0

def direct_dmg_gate(run,m,prev,statuses):
    """Check independently produced desktop launch provenance for the same GUI run."""
    def result(status,reason):
        return {'status':status,'reason':reason,'passed':status=='PASS'}

    launch_kind=prev.get('window',{}).get('launch_kind_operator')
    if launch_kind=='staged-official-app':
        return result('BLOCKED','Staged official app: direct original DMG desktop launch not demonstrated')
    if not launch_kind:
        return result('NOT_RUN','No direct original DMG desktop launch recorded')
    if launch_kind!='direct-dmg':
        return result('INVALID','Unrecognized GUI launch kind')
    if any(statuses.get(k)!='PASS' for k in ('dmg-source','window','native-trace')):
        return result('BLOCKED','Verified source, actual window and clean matching GUI trace required')
    if m.get('schema')!=2:
        return result('BLOCKED','Older run does not pin the original DMG input; create a new acceptance run')
    try:
        native=prev['native-trace']
        trace=under(run,native['evidence'],launch=True)
        launch_result=under(run,native['launch_result'],4*1024*1024,True)
        if not (source_record_ok(run,m,prev['dmg-source'])
                and equal_hex(native.get('evidence_sha256'),digest(trace))
                and equal_hex(native.get('launch_result_sha256'),digest(launch_result))):
            return result('INVALID','Source or GUI evidence changed after its acceptance observation')
        combined=read_json(launch_result)
        receipt=combined.pop('direct_dmg_launch',None)
        if receipt is None:
            return result('BLOCKED','Trusted launcher did not report original-DMG desktop provenance')
        if not isinstance(receipt,dict):
            return result('INVALID','Malformed direct-DMG launcher receipt')
        original=under(run,receipt['producer_source_result'],4*1024*1024,True)
        if not (equal_hex(receipt.get('producer_source_sha256'),digest(original)) and combined==read_json(original)):
            return result('INVALID','Generated result no longer matches the untouched launcher result')
        expected=make_direct_receipt(run,m,prev['dmg-source'],prev['window'],trace,original)
        if receipt!=expected:
            return result('INVALID','Generated receipt does not match independent launcher and UI evidence')
    except (ValueError,OSError,KeyError,TypeError,AttributeError,OverflowError):
        return result('INVALID','Missing, malformed, unsupported or mismatched direct-DMG launcher provenance')
    return result('PASS','Pinned original DMG desktop launch and generated matching native GUI provenance verified')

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
            path=under(run,a.evidence,1024*1024,True)
            e['evidence']=str(path.relative_to(run));e['evidence_sha256']=digest(path)
        elif case=='window':
            if a.launch_kind not in LAUNCH_KINDS:raise ValueError('Declare direct DMG or verified staged app')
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
            trace=under(run,a.evidence,launch=True);result=under(run,a.launch_result,4*1024*1024,True)
            e.update(evidence=str(trace.relative_to(run)),evidence_sha256=digest(trace),
                     launch_result=str(result.relative_to(run)),launch_result_sha256=digest(result))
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
                except (ValueError,OSError,KeyError,TypeError,AttributeError):good=False
                if not good:status='INVALID'
        last=max(last,seq.get(case,-1));rows.append({'case':case,'description':description,'status':status,'reason':e.get('reason','')})
    final=files_ok(run,m['nonce'],True)
    core_pass=final and all(r['status']=='PASS' for r in rows)
    direct=direct_dmg_gate(run,m,prev,{r['case']:r['status'] for r in rows})
    exact_pass=core_pass and direct['passed']
    report={'schema':2,'nonce':m['nonce'],'utc':stamp(),'version':m['version'],'commit':m['commit'],
            'dmg_sha256':m['dmg_hash'],'host_sha256':m['host_hash'],'required_cases':len(rows),
            'passed':sum(r['status']=='PASS' for r in rows),'core_acceptance_pass':core_pass,
            'direct_dmg_acceptance_pass':direct['passed'],'direct_dmg_gate':direct,
            'exact_target_acceptance_pass':exact_pass,'final_file_state_matched':final,
            'launch_kind_operator':prev.get('window',{}).get('launch_kind_operator'),
            'scope':'Exact target requires core UI acceptance and original-DMG desktop launch evidence. Tested workflow only, not every feature or extension.',
            'cases':rows}
    path=run/('acceptance-result-'+uuid.uuid4().hex[:8]+'.json');write_json(path,report);print(json.dumps(report,indent=2));print('Report:',path,file=sys.stderr)
    return 0 if (core_pass if getattr(a,'core_only',False) else exact_pass) else 1
def main():
    p=argparse.ArgumentParser(description=__doc__);sub=p.add_subparsers(dest='cmd',required=True)
    x=sub.add_parser('init')
    for k in ('dmg','sha256','version','commit','scion','out'):x.add_argument('--'+k,required=True)
    x=sub.add_parser('record');x.add_argument('--run',required=True);x.add_argument('--case',choices=CASES,required=True);x.add_argument('--outcome',choices=('pass','fail','blocked'),required=True)
    for k in ('note','seen','evidence','launch-result'):x.add_argument('--'+k)
    x.add_argument('--pid',type=int);x.add_argument('--hwnd',type=lambda s:int(s,0));x.add_argument('--attest',action='store_true');x.add_argument('--launch-kind',choices=LAUNCH_KINDS)
    x=sub.add_parser('observe');x.add_argument('--run',required=True);x.add_argument('--pid',type=int,required=True);x.add_argument('--hwnd',type=lambda s:int(s,0))
    x=sub.add_parser('produce-direct-receipt',help='Generate from untouched actual supported desktop launcher evidence; does not launch')
    x.add_argument('--run',required=True);x.add_argument('--evidence',required=True);x.add_argument('--launch-result',required=True)
    x=sub.add_parser('audit');x.add_argument('--run',required=True);x.add_argument('--core-only',action='store_true',help='Exit successfully for core UI acceptance only; never changes exact-target status')
    a=p.parse_args()
    try:
        if a.cmd=='init':init(a)
        elif a.cmd=='record':record(a)
        elif a.cmd=='observe':print(json.dumps(observe(a.pid,a.hwnd,load(a.run)[1]),indent=2))
        elif a.cmd=='produce-direct-receipt':return produce_direct_receipt(a)
        else:return audit(a)
        return 0
    except (ValueError,OSError,KeyError,TypeError) as e:print('Not recorded:',e,file=sys.stderr);return 2
if __name__=='__main__':sys.exit(main())
