"""Check local V2.1 evidence without altering historical worktrees."""
from pathlib import Path
import csv,sys,hashlib
from analyze import checked_log,rows,tagged,single,model_check,root

def audit(out):
    evidence=root/'research/v2.1/evidence'
    models=rows(evidence/'round4/model_cases.csv')
    base=Path(models[0]['evidence']).parents[3]
    report=[]
    def log(path,kind):
        row=dict(kind=kind,path=str(path),status='missing',sha256='')
        report.append(row)
        if not path.is_file(): return
        text=checked_log(path)
        row.update(status='PASS',sha256=hashlib.sha256(path.read_bytes()).hexdigest())
        return text
    for r in models:
        text=log(Path(r['evidence']),'model')
        if text:
            model_check(text,int(r['mode'][1:]),r['model'])
            for tag in ['PHASE10_BASELINE','PHASE11_OBS','PHASE10_RUNTIME']:
                for k,v in single(text,tag).items():
                    if k in r and k!='mode': assert str(v)==r[k],(k,v,r[k])
    for r in rows(evidence/'round3/budget_cases.csv'):
        text=log(base/'full/budget'/('phase21_budget_case'+r['case_id'])/'stdout.log','budget')
        if not text: continue
        if r['expected']=='RANGE':
            assert all(str(v)==r[k] for k,v in single(text,'V21_BUDGET_REJECT').items())
        else:
            model_check(text,int(r['mode']),r['model'])
            assert single(text,'PHASE10_BASELINE')['total_cycles']==int(r['total_cycles'])
    for cid in range(4):
        text=log(base/'direct'/f'phase21_gemm_case{cid}/stdout.log','boundary')
        if not text: continue
        gold=[r for r in rows(evidence/'round3/boundary_gemm.csv') if int(r['case_id'])==cid]
        for d,r in zip(tagged(text,'V21_GEMM_PASS'),gold,strict=True):
            assert all(str(v)==r[k] for k,v in d.items())
    with (out/'history_logs.csv').open('w',newline='') as f:
        w=csv.DictWriter(f,report[0])
        w.writeheader()
        w.writerows(report)
    print('history logs verified',sum(i['status']=='PASS' for i in report),'/',len(report))
if __name__=='__main__': audit(Path(sys.argv[1]))
