from run_r4 import *
out=Path(os.environ['OUT'])
while not (out/'winner_final.json').exists():time.sleep(10)
while not (out/'E_probe/probe/simv_sw_val').exists():time.sleep(5)
w=json.loads((out/'winner_final.json').read_text())
stage(out,[(8,c,20261218,'phase10','probe',False,'E') for c in (506,507)])
for c,rows in w.items():
    key=f'E_8_COMBO_probe_phase10_{c}_20261218'
    for f in (out/'runs_r4'/key).glob('try*/result.json'):
        if json.loads(f.read_text())['ok']:
            t=int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',(f.parent/'stdout.log').read_text())[1])
            rows.append([t,8,'E',False]);rows.sort();break
    if rows[0][1]==8:
        stage(out,[(8,int(c),20261218,'phase10','probe',True,'E')])
        for f in (out/'runs_r4'/f'E_8_EXT_probe_phase10_{c}_20261218').glob('try*/result.json'):
            if json.loads(f.read_text())['ok']:
                t=int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',(f.parent/'stdout.log').read_text())[1])
                rows.append([t,8,'E',True]);rows.sort();break
(out/'winner_with_bridge.json').write_text(json.dumps(w,indent=2))
print('FINAL_WITH_BRIDGE',w,flush=True)
