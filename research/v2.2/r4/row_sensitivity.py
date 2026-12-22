from pathlib import Path
import sys,json,re,csv,math
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import observe as o
out=Path(sys.argv[1]);results=[]
for c in (506,507):
 key=f'HF_6_COMBO_probe_phase10_{c}_20261218'
 d=json.loads((out/'derived_r4'/(key+'.json')).read_text())
 log=next((out/'runs_r4'/key).glob('try*/stdout.log')).read_text()
 calls=o.parse_calls(log)
 ln=[x for x in d['sfu'] if x['opcode']==56]
 assert len(ln)==144
 groups=[ln[i:i+16] for i in range(0,144,16)]
 by={}
 def add(role,a,b):
  assert a<=b
  by.setdefault(role,[]).append((a,b))
 for rows in groups:
  x,y=rows[0],rows[-1]
  win,=[w for w in d['ln_windows'] if w['start']<=x['launch'] and w['end']>=y['done']]
  slot=sorted((a,b) for a,b,addr,n,_,stack in calls['dpi_ddr_write'] if win['start']<=a<b<=x['launch'] and 0x8000<=addr<0x9040 and n==64)
  assert len(slot) in (16,17)
  for a,b in slot[1:16]:add('ln_extra_slot',a,b)
  for a,b in zip(rows,rows[1:]):add('ln_gap',a['done'],b['launch'])
  for name in ('dpi_read32_checked','dpi_write32_checked'):
   for a,b,addr,_,_,stack in calls[name]:
    if win['start']<=a<b<=win['end'] and 'nma_wait_all' in stack and (addr in (156,204) or 73728<=addr<73728+65*16):
     add('ln_cpl_all_upper',a,b)
 macro=d['macro_children'];assert len(macro)==256
 for i in range(0,256,16):
  rows=macro[i:i+16]
  for x,y in zip(rows,rows[1:]):add('sm_macro_gap',x['done'],y['launch'])
  add('sm_handoff_upper',rows[0]['parallel_decode'],rows[0]['launch'])
  add('sm_parent_finish_upper',rows[-1]['done'],rows[-1]['parent_cpl'])
 lists=[int(x) for x in re.findall(r'\[R3_MACRO_LIST_USE\] list=(\d+) reused=0',log)]
 stage=[x for x in d['traffic'] if x['direction']=='nma_rt_stage_to_spad' and x.get('head',-1)>=0 and x.get('addr') in lists and x['bytes']==1024]
 assert len(stage)==len(lists)==4
 for x in stage:add('sm_macro_list',x['start'],x['end'])
 # Union intervals to avoid double-counting service overlapping inter-row gaps.
 ranges=sorted(a for v in by.values() for a in v)
 union=[]
 for a,b in ranges:
  if union and a<=union[-1][1]:union[-1]=(union[-1][0],max(b,union[-1][1]))
  else:union.append((a,b))
 upper=sum(b-a for a,b in union)
 base=d['runs'][0]['total_cycles']
 for latency in (1,2,4,8):
  for cost in (8,16,32,64):
   results.append(dict(case=c,baseline=base,threshold=math.ceil(base/20),upper_union=upper,
      conditional=upper-(135+240)*latency-25*cost,row_switch=latency,parent_cost=cost,
      **{k:sum(b-a for a,b in v) for k,v in by.items()}))
with (out/'row_sensitivity.csv').open('w',newline='') as f:
 w=csv.DictWriter(f,fieldnames=list(results[0]));w.writeheader();w.writerows(results)
print(results[0]);print(results[16])
