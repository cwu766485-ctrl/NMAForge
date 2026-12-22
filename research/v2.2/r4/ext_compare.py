from run_r4 import *
out=Path(os.environ['OUT'])
while not (out/'winner_a.json').exists():time.sleep(10)
w=json.loads((out/'winner_a.json').read_text())
s=[]
for c,rows in w.items():
    t,v,b=rows[0];c=int(c)
    s.extend([(0,c,20261218,'phase10','probe',True,'A'),(v,c,20261218,'phase10','probe',True,b)])
stage(out,s)
r={}
for c,rows in w.items():
    x=[(*row,False) for row in rows]
    for v,b in [(0,'A'),(rows[0][1],rows[0][2])]:
        key=f'{b}_{v}_EXT_probe_phase10_{c}_20261218'
        for f in (out/'runs_r4'/key).glob('try*/result.json'):
            if json.loads(f.read_text())['ok']:
                t=int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',(f.parent/'stdout.log').read_text())[1])
                x.append((t,v,b,True));break
    r[c]=sorted(x)
(out/'winner_final.json').write_text(json.dumps(r,indent=2))
print('FINAL',r,flush=True)
