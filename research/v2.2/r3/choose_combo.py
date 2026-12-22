from run_r3 import *
out=Path(sys.argv[1])
def measured(v,c):
    p=out/'r3_runs'/f'probe_{names[v]}_phase10_{c}_20261218'
    for f in p.glob('try*/result.json'):
        if json.loads(f.read_text())['ok']:
            return int(re.search(r'\[PHASE10_BASELINE\].*?total_cycles=(\d+)',(f.parent/'stdout.log').read_text())[1])
    return 10**12
current=json.loads((out/'winner.json').read_text())
winner=min(range(12),key=lambda v:sum(measured(v,c) for c in [506,507]))
assert all(measured(winner,c)<10**12 for c in [506,507])
if winner!=current:
    (out/'initial_winner.json').write_text(json.dumps(current))
    (out/'winner.json').write_text(json.dumps(winner))
    assert winner in (10,11)
    specs=[(winner,c,20261218,'phase10') for c in (526,527)]
    specs += [(winner,c,s,'phase10') for s in (20261219,20261220) for c in (506,507)]
    specs += [(winner,c,20261218,'phase21_budget') for c in [4,5,6,7,10,11]]
    (out/'expected_final_winner.json').write_text(json.dumps(specs,indent=2))
    subprocess.run(['python3',str(Path(__file__).with_name('combo_build_v1.py')),str(out),'clean'],check=True)
    def launch(spec,kind):
        subprocess.run(['python3',str(Path(__file__).with_name('combo_run.py')),str(out),kind,*map(str,spec)],check=True)
    with ThreadPoolExecutor(2) as pool:
        list(pool.map(lambda spec:launch(spec,'probe'),specs))
        list(pool.map(lambda c:launch((winner,c),'clean'),[506,507]))
print('FINAL_WINNER',names[winner])
