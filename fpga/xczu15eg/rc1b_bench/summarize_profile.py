import csv
import json
import statistics
import subprocess
import sys
from pathlib import Path

if not __debug__:
    raise RuntimeError("Evidence checks require Python assertions. Disable -O.")

out=Path(sys.argv[1])
subprocess.run([sys.executable,str(Path(__file__).with_name('summarize_inference.py')),str(out)],check=True)
run=json.loads((out/'run.json').read_text())
baseline=json.loads(Path(sys.argv[2]).read_text())
nonce=run['nonce']
lines=(out/'uart.log').read_text().splitlines()
start=f'RC_BEGIN stage=8 nonce={nonce}'
end=f'RC_END stage=8 nonce={nonce} result=0'
with (out/'inference_samples.csv').open(newline='') as f:
    measured={(r['model'],r['mode'],int(r['pair'])):int(r['ticks'])
              for r in csv.DictReader(f) if r['mode'] in ('M3','M3_DIRECT')}
rows=[]
for line in lines[lines.index(start):lines.index(end)+1]:
    if not line.startswith('INFER_PROFILE '):
        continue
    _,got,model,mode,pair,move,submit,wait,c_move,c_submit,c_wait=line.split()
    assert got==nonce
    pair,move,submit,wait,c_move,c_submit,c_wait=map(int,(pair,move,submit,wait,c_move,c_submit,c_wait))
    total=measured[model,mode,pair]
    assert total>=move+submit+wait and min(move,submit,wait,c_move,c_submit,c_wait)>0
    rows.append((model,mode,pair,total,move,submit,wait,total-move-submit-wait,c_move,c_submit,c_wait))
assert [r[:3] for r in rows]==list(measured) and len(rows)==120
columns=['model','mode','pair','total_ticks','move_ticks','submit_ticks','wait_ticks','outside_ticks',
         'move_calls','submit_calls','wait_calls']
with (out/'profile_samples.csv').open('w',newline='') as f:
    w=csv.writer(f);w.writerow(columns);w.writerows(rows)
summary={}
for model in ('TinyGPT2','TinyViT'):
    for mode in ('M3','M3_DIRECT'):
        selected=[r for r in rows if r[:2]==(model,mode)]
        data={key:statistics.median(r[i] for r in selected)*1e3/run['timer_hz']
              for i,key in enumerate(['total_ms','move_ms','submit_ms','wait_ms','outside_ms'],3)}
        data.update({name:statistics.median(r[i] for r in selected) for i,name in enumerate(columns[-3:],8)})
        previous=baseline[model]['modes'][mode]['median_ms']
        data['profile_over_original']=data['total_ms']/previous
        summary[f'{model}/{mode}']=data
        print(model,mode,{k:round(v,4) for k,v in data.items()})
(out/'profile_summary.json').write_text(json.dumps(summary,indent=2)+'\n')
