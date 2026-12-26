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
    self.source=self.run/'launch/source.json';h.write_json(self.source,{'passed':True,'direct_arm64':True,'macho_arm64':True,'metadata_matches':True,'timed_out':False,'exit_code':0,'node_version':'v24.22.3','expected_version':self.m['version'],'expected_commit':self.m['commit'],'host_sha256':self.m['host_hash'],'dmg_sha256':self.m['dmg_hash']})
    self.trace=self.run/'launch/trace.txt';self.trace.write_text('[scion] native ARM64 direct execution: /tmp/Visual Studio Code.app/Contents/MacOS/Code\n[scion] window visibility id=1 shown=1\n')
    self.result=self.run/'launch/result.json';h.write_json(self.result,{'direct_arm64':True,'timed_out':False,'exit_code':0,'host_sha256':self.m['host_hash'],'fatal':[],'renderer_losses':0})
    self.w={'pid':1,'hwnd':2,'width':1000,'height':700,'title_is_vscode':True,'host_hash':self.m['host_hash'],'created':h.stamp()}
 def tearDown(self):self.tmp.cleanup()
 def rec(self,case,seen=None,outcome='pass',attest=True,**kw):
    args=dict(run=self.run,case=case,seen=seen,outcome=outcome,attest=attest,pid=1,hwnd=2,note='synthetic test',evidence=None,launch_result=None,launch_kind=None)
    args.update(kw)
    with contextlib.redirect_stdout(io.StringIO()):h.record(N(**args))
 def audit_report(self,core_only=False):
    out=io.StringIO()
    with contextlib.redirect_stdout(out),contextlib.redirect_stderr(io.StringIO()):rc=h.audit(N(run=self.run,core_only=core_only))
    return rc,json.loads(out.getvalue())
 def audit(self,core_only=False):return self.audit_report(core_only)[0]
 def start(self,kind='staged-official-app'):
    self.rec('dmg-source',evidence=self.source);self.rec('window',launch_kind=kind)
 def direct_provenance(self,**overrides):
    # Synthetic trusted-launcher result fields, never native evidence.
    proof=dict(schema=1,run_nonce=self.n,launch_kind='direct-dmg',mode='desktop',node_mode=False,
               initial_input_argument=str(self.dmg),arguments=[str(self.dmg)],
               supported_isolated_desktop_launch=True,automatic_window_report_seconds=0,
               verified_before_launch=True,metadata_matches=True,macho_arm64=True,
               app_version=self.m['version'],app_commit=self.m['commit'],
               dmg_sha256=self.m['dmg_hash'],dmg_size=self.dmg.stat().st_size,
               pid=self.w['pid'],process_created_utc=self.w['created'])
    proof.update(overrides);return proof
 def set_provenance(self,proof):
    j=h.read_json(self.result);j['launch_provenance']=proof;self.result.write_text(json.dumps(j))
 def set_receipt(self,proof):
    j=h.read_json(self.result);j['direct_dmg_launch']=proof;self.result.write_text(json.dumps(j))
 def produce(self):
    original=self.result.read_bytes()
    out=io.StringIO()
    with contextlib.redirect_stdout(out):
        self.assertEqual(h.produce_direct_receipt(N(run=self.run,launch_result=self.result,evidence=self.trace)),0)
    info=json.loads(out.getvalue());self.assertTrue(info['core_ui_pass_not_asserted'])
    self.assertEqual(original,self.result.read_bytes())
    self.produced=Path(info['result'])
    return self.produced
 def assert_partial(self,status):
    rc,report=self.audit_report()
    self.assertEqual(rc,1);self.assertEqual(report['passed'],13)
    self.assertTrue(report['core_acceptance_pass'])
    self.assertFalse(report['direct_dmg_acceptance_pass'])
    self.assertFalse(report['exact_target_acceptance_pass'])
    self.assertEqual(report['direct_dmg_gate']['status'],status)
    self.assertEqual(self.audit(core_only=True),0)
    self.assertNotIn(str(self.dmg),json.dumps(report))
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
 def mocked_workflow(self,kind='staged-official-app',proof=None,finish=True,reject=False):
    if proof is not None:self.set_provenance(proof)
    with patch.object(h,'observe',return_value=self.w),patch.object(h,'gone',return_value=True):
        self.start(kind);self.rec('workbench','SCION_WORKBENCH_'+self.n);self.rec('secondary','SCION_SECONDARY_'+self.n);self.rec('selection-menu','select_'+self.n)
        with self.assertRaises(ValueError):self.rec('save','edited_'+self.n)
        (self.run/'workspace/fixture.txt').write_text(self.f['edited']);self.rec('save','edited_'+self.n);self.rec('resize-before')
        with self.assertRaises(ValueError):self.rec('resize-after','edited_'+self.n)
        with patch.object(h,'observe',return_value=dict(self.w,width=900)):self.rec('resize-after','edited_'+self.n)
        self.rec('language-feature','scionProof_'+self.n);self.rec('terminal','SCION_TERMINAL_'+self.n);self.rec('close')
        record_result=self.result
        if proof is not None:
            if reject:
                with self.assertRaises(ValueError):self.produce()
                self.assertEqual(list(self.result.parent.glob('gui-result-direct-*.json')),[])
            else:record_result=self.produce()
        self.rec('native-trace',evidence=self.trace,launch_result=record_result)
        if finish:self.rec('reopen','edited_'+self.n)
 def test_mocked_staged_workflow_remains_core_only(self):
    self.mocked_workflow()
    self.assert_partial('BLOCKED')
    (self.run/'workspace/secondary.txt').write_text('changed')
    self.assertEqual(self.audit(core_only=True),1)
 def test_claimed_direct_launch_without_receipt_is_partial(self):
    self.mocked_workflow('direct-dmg');self.assert_partial('BLOCKED')
 def test_staged_workflow_cannot_be_promoted_by_direct_receipt(self):
    self.mocked_workflow('staged-official-app',self.direct_provenance(),reject=True);self.assert_partial('BLOCKED')
 def test_mocked_direct_workflow_needs_complete_core(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(),finish=False)
    rc,report=self.audit_report()
    self.assertEqual(rc,1);self.assertFalse(report['core_acceptance_pass'])
    self.assertTrue(report['direct_dmg_acceptance_pass'])
    self.assertFalse(report['exact_target_acceptance_pass'])
    self.assertEqual(report['passed'],12)
 def test_mocked_direct_workflow_complete(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance())
    rc,report=self.audit_report()
    self.assertEqual(rc,0);self.assertTrue(report['core_acceptance_pass'])
    self.assertTrue(report['direct_dmg_acceptance_pass'])
    self.assertTrue(report['exact_target_acceptance_pass'])
    self.assertEqual(report['passed'],13)
    self.assertNotIn(str(self.dmg),json.dumps(report))
    (self.run/'workspace/fixture.txt').write_text('not the recorded edit')
    self.assertEqual(self.audit(),1)
 def test_false_receipt_is_invalid(self):
    self.mocked_workflow('direct-dmg',False,reject=True);self.assert_partial('BLOCKED')
 def test_node_mode_not_desktop(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(node_mode=True),reject=True);self.assert_partial('BLOCKED')
 def test_staged_initial_input_is_invalid(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(initial_input_argument=str(self.dmg.with_suffix('.app'))),reject=True);self.assert_partial('BLOCKED')
 def test_wrong_app_commit(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(app_commit='b'*40),reject=True);self.assert_partial('BLOCKED')
 def test_wrong_source_hash(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(dmg_sha256='0'*64),reject=True);self.assert_partial('BLOCKED')
 def test_wrong_host(self):
    j=h.read_json(self.result);j['host_sha256']='0'*64;self.result.write_text(json.dumps(j))
    self.assertFalse(h.gui_ok(self.run,self.m,self.trace,self.result))
 def test_wrong_run(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(run_nonce='0'*12),reject=True);self.assert_partial('BLOCKED')
 def test_wrong_pid(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(pid=self.w['pid']+1),reject=True);self.assert_partial('BLOCKED')
 def test_wrong_process_time(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(process_created_utc='2000-01-01T00:00:00+00:00'),reject=True);self.assert_partial('BLOCKED')
 def test_trace_changed_after_production(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance())
    self.trace.write_text(self.trace.read_text()+'changed')
    self.assert_partial('INVALID')
 def test_raw_launcher_result_changed_after_production(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance())
    self.set_provenance(self.direct_provenance(automatic_window_report_seconds=1))
    self.assert_partial('INVALID')
 def test_unsupported_direct_launcher_path(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(supported_isolated_desktop_launch=False),reject=True)
    self.assert_partial('BLOCKED')
 def test_automatic_window_count_probe_rejected(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(automatic_window_report_seconds=3),reject=True)
    self.assert_partial('BLOCKED')
 def test_cli_only_invocation_rejected(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(arguments=[str(self.dmg),'--version']),reject=True)
    self.assert_partial('BLOCKED')
 def test_staged_launch_record_rejected_even_with_direct_label(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(launch_kind='staged-official-app'),reject=True)
    self.assert_partial('BLOCKED')
 def test_node_launch_record_rejected_even_with_direct_label(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance(launch_kind='direct-dmg-node',mode='node',node_mode=True),reject=True)
    self.assert_partial('BLOCKED')
 def test_pinned_original_file_changed_rejected(self):
    with patch.object(h,'observe',return_value=self.w):
        self.start('direct-dmg')
        self.set_provenance(self.direct_provenance())
    self.dmg.write_bytes(b'changed after init')
    with self.assertRaises(ValueError):self.produce()
    self.assertEqual(list(self.result.parent.glob('gui-result-direct-*.json')),[])
 def test_unproduced_operator_receipt_rejected(self):
    self.set_receipt(self.direct_provenance())
    self.mocked_workflow('direct-dmg')
    self.assert_partial('INVALID')
 def test_production_after_native_trace_rejected(self):
    self.mocked_workflow('direct-dmg')
    self.set_provenance(self.direct_provenance())
    with self.assertRaises(ValueError):self.produce()
 def test_receipt_added_after_acceptance_is_invalid(self):
    self.mocked_workflow('direct-dmg')
    self.set_receipt(self.direct_provenance());self.assert_partial('INVALID')
 def test_legacy_manifest_can_audit_core_but_not_direct(self):
    self.mocked_workflow('direct-dmg',self.direct_provenance())
    m=h.read_json(self.run/'manifest.json');m['schema']=1
    m.pop('original_dmg_path');m.pop('original_dmg_size')
    (self.run/'manifest.json').write_text(json.dumps(m))
    self.assert_partial('BLOCKED')
 def test_source_probe_requires_clean_node_result(self):
    j=h.read_json(self.source);j['timed_out']=True;self.source.write_text(json.dumps(j))
    self.assertFalse(h.source_ok(self.run,self.m,self.source))
 def test_gui_result_requires_explicit_renderer_loss_count(self):
    j=h.read_json(self.result);j.pop('renderer_losses');self.result.write_text(json.dumps(j))
    self.assertFalse(h.gui_ok(self.run,self.m,self.trace,self.result))
 def test_nonwindows_block(self):
    if h.os.name!='nt':
        with self.assertRaises(ValueError):h.observe(1,None,self.m)
if __name__=='__main__':unittest.main()
