"""Synthetic unit tests of the harness ONLY; do not count as native app tests."""
import contextlib,io,json,tempfile,unittest
from pathlib import Path
from types import SimpleNamespace as N
from unittest.mock import patch
import acceptance as h
class Harness(unittest.TestCase):
 def setUp(self):
    self.tmp=tempfile.TemporaryDirectory();root=Path(self.tmp.name)
    self.dmg=root/'test.dmg';self.dmg.write_bytes(b'not a real app')
    self.exe=root/'scion.exe';b=bytearray(128);b[:2]=b'MZ';b[60:64]=(64).to_bytes(4,'little');b[64:70]=b'PE\0\0\x64\xaa';self.exe.write_bytes(b)
    self.init=N(dmg=str(self.dmg),sha256=h.digest(self.dmg),version='1.151.1',commit='a'*40,scion=str(self.exe),out=str(root/'out'))
    with contextlib.redirect_stdout(io.StringIO()):h.init(self.init)
    self.run=next((root/'out').iterdir());_,self.m,_=h.load(self.run);self.n=self.m['nonce'];self.f=h.fixtures(self.n)
    self.source=self.run/'launch/source.json';h.write_json(self.source,{'passed':True,'direct_arm64':True,'macho_arm64':True,'metadata_matches':True,'expected_version':self.m['version'],'expected_commit':self.m['commit'],'host_sha256':self.m['host_hash'],'dmg_sha256':self.m['dmg_hash']})
    self.trace=self.run/'launch/trace.txt';self.trace.write_text('[scion] native ARM64 direct execution: /tmp/Visual Studio Code.app/Contents/MacOS/Code\n[scion] window visibility id=1 shown=1\n')
    self.result=self.run/'launch/result.json';h.write_json(self.result,{'direct_arm64':True,'timed_out':False,'exit_code':0,'host_sha256':self.m['host_hash'],'fatal':[],'renderer_losses':0})
    self.w={'pid':1,'hwnd':2,'width':1000,'height':700,'title_is_vscode':True,'host_hash':self.m['host_hash'],'created':h.stamp()}
 def tearDown(self):self.tmp.cleanup()
 def rec(self,case,seen=None,outcome='pass',attest=True,**kw):
    args=dict(run=self.run,case=case,seen=seen,outcome=outcome,attest=attest,pid=1,hwnd=2,note='synthetic test',evidence=None,launch_result=None,launch_kind=None)
    args.update(kw)
    with contextlib.redirect_stdout(io.StringIO()):h.record(N(**args))
 def audit(self):
    with contextlib.redirect_stdout(io.StringIO()),contextlib.redirect_stderr(io.StringIO()):return h.audit(N(run=self.run))
 def start(self):
    self.rec('dmg-source',evidence=self.source);self.rec('window',launch_kind='staged-official-app')
 def test_bad_hash(self):
    self.init.sha256='0'*64
    with self.assertRaises(ValueError):h.init(self.init)
 def test_path_scope(self):
    with self.assertRaises(ValueError):h.under(self.run,self.dmg)
 def test_node_only_trace(self):
    self.trace.write_text('[scion] native ARM64 direct execution: /tmp/Visual Studio Code.app/Contents/MacOS/Code\n')
    self.assertFalse(h.gui_ok(self.run,self.m,self.trace,self.result))
 def test_timeout_is_not_quit(self):
    j=h.read_json(self.result);j['timed_out']=True;self.result.write_text(json.dumps(j))
    self.assertFalse(h.gui_ok(self.run,self.m,self.trace,self.result))
 def test_blank(self):
    with patch.object(h,'observe',return_value=self.w):self.start();self.rec('workbench',outcome='fail')
    self.assertEqual(self.audit(),1)
 def test_requires_exact_marker_and_attestation(self):
    with patch.object(h,'observe',return_value=self.w):
        self.start()
        with self.assertRaises(ValueError):self.rec('workbench','wrong')
        with self.assertRaises(ValueError):self.rec('workbench','SCION_WORKBENCH_'+self.n,attest=False)
 def test_mocked_workflow(self):
    with patch.object(h,'observe',return_value=self.w),patch.object(h,'gone',return_value=True):
        self.start();self.rec('workbench','SCION_WORKBENCH_'+self.n);self.rec('secondary','SCION_SECONDARY_'+self.n);self.rec('selection-menu','select_'+self.n)
        with self.assertRaises(ValueError):self.rec('save','edited_'+self.n)
        (self.run/'workspace/fixture.txt').write_text(self.f['edited']);self.rec('save','edited_'+self.n);self.rec('resize-before')
        with self.assertRaises(ValueError):self.rec('resize-after','edited_'+self.n)
        with patch.object(h,'observe',return_value=dict(self.w,width=900)):self.rec('resize-after','edited_'+self.n)
        self.rec('language-feature','scionProof_'+self.n);self.rec('terminal','SCION_TERMINAL_'+self.n);self.rec('close');self.rec('native-trace',evidence=self.trace,launch_result=self.result);self.rec('reopen','edited_'+self.n)
    self.assertEqual(self.audit(),0)
    (self.run/'workspace/secondary.txt').write_text('changed')
    self.assertEqual(self.audit(),1)
 def test_nonwindows_block(self):
    if h.os.name!='nt':
        with self.assertRaises(ValueError):h.observe(1,None,self.m)
if __name__=='__main__':unittest.main()
