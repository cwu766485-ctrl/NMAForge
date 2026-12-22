import csv,hashlib,json,sys,zipfile
from pathlib import Path
def audit(r1):
    package=r1/'NMAForge_V2.2_R1_Feedback.zip'
    digest=hashlib.sha256(package.read_bytes()).hexdigest()
    assert digest=='57ce4ea4884065cc3b47e572f8cb60277307d15b2177cb91eaae1a824a707bbc'
    with zipfile.ZipFile(package) as z:
        assert not z.testzip()
        for name in ['REPORT_CN.md','REPRODUCE.md','checks.csv','cases.csv','host_dut_overlap.csv','cycle_partition.csv','sfu_rows.csv','memory_traffic.csv','sensitivity.csv','signal_map.csv','manifest.json']:
            assert z.read(name)==(r1/name).read_bytes()
    def rows(n):return list(csv.DictReader((r1/(n+'.csv')).open()))
    checks=rows('checks')
    assert len(checks)==37 and sum(d['build']=='probe' for d in checks)==35
    assert all(d['runner']=='PASS' for d in checks)
    history=json.loads((r1/'manifest.json').read_text())
    assert len(history['attempts']['interrupted'])==4
    for d in history['attempts']['interrupted']:
        assert any(x['run']==d['directory'].split('/')[-1] for x in checks)
    print('R1',digest,history['pin'])
    for cid in [506,507]:
        run='phase10_case'+str(cid)
        c,=[x for x in rows('cases') if x['run']==run]
        st=sorted((int(r['start']),int(r['end'])) for r in rows('ln_inputs') if r['run']==run and r['role']!='X' and int(r['row']))
        assert len(st)==270 and all(v<=u for (_,v),(u,_) in zip(st,st[1:]))
        assert sum(v-u for u,v in st)==79650
        assert sum(int(x['cycles']) for x in rows('host_dut_overlap') if x['run']==run)==int(c['total_cycles'])
        print(run,c['total_cycles'],len(st),sum(v-u for u,v in st))
if __name__=='__main__':audit(Path(sys.argv[1]))
