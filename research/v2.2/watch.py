"""Audit only closed simulations. Never open an in-progress trace."""
import json,sys,time,traceback,subprocess
from pathlib import Path
from run_r1 import groups,kit
out=Path(sys.argv[1])
cache=out/'derived'
cache.mkdir(exist_ok=True)
if len(sys.argv)>2:
    from analyze import parse_one
    name=sys.argv[2]
    data=parse_one(out/'probe'/name)
    tmp=cache/(name+'.tmp')
    tmp.write_text(json.dumps(data,default=int))
    tmp.replace(cache/(name+'.json'))
else:
    seen=set()
    while len(seen)<35:
        for gate,cid in sum(groups,[]):
            name=f'{gate}_case{cid}'
            path=out/'probe'/name
            if name in seen or not (path/'result.json').exists(): continue
            seen.add(name)
            proc=subprocess.run([sys.executable,'-B',__file__,str(out),name])
            print(name,'AUDITED' if not proc.returncode else 'AUDIT ERROR',flush=True)
        if len(seen)<35: time.sleep(8)
