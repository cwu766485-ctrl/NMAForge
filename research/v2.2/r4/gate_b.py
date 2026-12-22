from pathlib import Path
import json,sys,math
out=Path(sys.argv[1])
winners=json.loads((out/'winner_with_bridge.json').read_text())
result={}
for case,order in winners.items():
 t,v,base,ext=order[0]
 key=f'{base}_{v}_{"EXT" if ext else "COMBO"}_probe_phase10_{case}_20261218'
 data=json.loads((out/'derived_r4'/f'{key}.json').read_text())
 ffn=data['ffn'];assert len(ffn)==64 and all(x['mode']=='pair' for x in ffn)
 interval=sum(x['last']-x['first']+1 for x in ffn)
 busy=sum(x['busy'] for x in ffn)
 gaps=sum(x['gap'] for x in ffn)
 # Retain all other measured software/queue costs in conservative case.
 raw=busy-64*324
 # One fewer externally staged descriptor per pair (except multi-tile macro).
 # Conservative zero extra command savings vs optimistic measured 32 ticks / slot.
 # The grouped macro may cost more than the old parallel batch; report explicit bridge.
 cmd_ticks=0 if v==7 else 32*64
 result[case]=dict(key=key,T=t,variant=v,base=base,ffn_window=interval,busy=busy,gaps=gaps,
   boundary=math.ceil(t/20),no_new_overhead=raw,extra4=raw-4*64,extra16=raw-16*64,
   optimistic=raw+cmd_ticks+gaps,cmd_host_bound=cmd_ticks)
(out/'gate_b.json').write_text(json.dumps(result,indent=2))
print(json.dumps(result,indent=2))
assert all(x['optimistic']>=x['boundary'] for x in result.values())
