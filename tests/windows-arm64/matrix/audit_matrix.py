#!/usr/bin/env python3
"""Independently check a completed matrix run against its raw output logs."""
import argparse, json, re, sys
from pathlib import Path
sys.dont_write_bytecode = True
from run_matrix import SUITES

def main():
    ap=argparse.ArgumentParser();ap.add_argument('result_dir',type=Path);ns=ap.parse_args();root=ns.result_dir.resolve()
    result=json.loads((root/'matrix-results.json').read_text(encoding='utf-8-sig'))
    specs={s[0]:s for s in SUITES}; unique={}; verified=0;total_evals=0
    for row in result['suites']:
        name=row['name']; spec=specs[name]
        if row['status']!='PASS': raise SystemExit('Cannot count incomplete fixture as PASS: '+name)
        if row['exit']!=0 or row['processError'] or not row['nativeTrace'] or not row['expectedMarkerMatched'] or not row['completeAssertionDump']:raise SystemExit('Invalid pass metadata: '+name)
        stdout=(root/'logs'/f'{name}.stdout.txt').read_text(encoding='utf-8');stderr=(root/'logs'/f'{name}.stderr.txt').read_text(encoding='utf-8')
        if 'native arm64 direct execution' not in stderr.lower() or not re.search(spec[4],stdout,re.S):raise SystemExit('Missing actual native trace or expected marker: '+name)
        parsed=[]; ends=[]
        for line in stdout.splitlines():
            if line.startswith('SCION_ASSERT\t'):
                _,suite,lin,ident,seen,bad,expr=line.split('\t',6)
                if suite!=name or int(seen)<1 or int(bad)!=0:raise SystemExit('Bad assertion record: '+name)
                parsed.append({'source':spec[1],'line':int(lin),'callsite':int(ident),'observations':int(seen),'failures':int(bad),'expression':expr})
            elif line.startswith('SCION_MATRIX_END\t'):
                _,suite,count,ret=line.split('\t'); ends.append((suite,int(count),int(ret)))
        if ends!=[(name,len(parsed),0)] or parsed!=row['assertions'] or len({r['callsite'] for r in parsed})!=len(parsed):raise SystemExit('Raw assertion dump inconsistent: '+name)
        for item in parsed:
            key=(item['source'],' '.join(item['expression'].split())); unique[key]=unique.get(key,0)+item['observations']; total_evals+=item['observations']
        verified+=1
        print(f'{name:20} {len(parsed):4} callsites matched natively')
    summary=result['summary']
    if (summary['uniquePassedAssertions'],summary['uniqueObservedAssertions'],summary['uniqueFailedAssertions'],summary['notCreditedFromIncompleteSuites'],summary['assertionEvaluationsNotCountedAsCases'],summary['suitesPassed']) != (len(unique),len(unique),0,0,total_evals,verified):raise SystemExit('Recomputed aggregate differs from report')
    print(f'Verified {verified} native fixture runs; {len(unique)} distinct observed assertions passed; {total_evals} evaluations (not distinct cases).')
    return 0
if __name__=='__main__':sys.exit(main())