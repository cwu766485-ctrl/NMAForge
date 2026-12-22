from pathlib import Path
from collections import Counter
import csv,hashlib,json,os,re,sys
import numpy as np
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import observe as ob
out=Path(os.environ['OUT']); b=out/'r4_input'
def historical_path(path):
    p=Path(path)
    if p.is_file():
        relative=Path(*p.parts[-3:])
    else:
        relative=Path(*p.parts[-2:])
        if p.suffix in ('.json','.log','.trace'):
            relative=Path(*p.parts[-3:])
    local=Path(os.environ.get('R5_R4_RAW',str(out/'r4_raw')))/relative
    return local if local.exists() else p

def rows(name):
    return list(csv.DictReader((b/(name+'.csv')).open()))
def write(name,rr):
    keys=list(dict.fromkeys(k for r in rr for k in r))
    with (out/(name+'.csv')).open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=keys);w.writeheader();w.writerows(rr)
raw=rows('raw_manifest')
for r in raw:
    p=historical_path(r['path'])
    assert p.stat().st_size==int(r['bytes'])
    with p.open('rb') as f: assert hashlib.file_digest(f,'sha256').hexdigest()==r['sha256']
attempts=rows('all_attempts')
assert len(attempts)==146 and sum(r['ok']=='True' for r in attempts)==144
for r in attempts:
    log=(historical_path(r['path'])/'stdout.log').read_text()
    if r['ok']=='True':
        assert int(r['rc'])==0 and '[SW_VAL_PASS]' in log and '[SW_VAL_CHECKER_SUMMARY]' in log
        assert all(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',log)==['0'] for k in ['WARNING','ERROR','FATAL'])
print('Historical raw files',len(raw),'attempts',len(attempts))
allruns=rows('runs'); assert len(allruns)==84
allffn=rows('ffn'); allgemm=rows('gemms'); alltraffic=rows('traffic'); allphase=rows('sfu')
allpaired=rows('paired'); by={r['run']:r for r in allruns}
for r in allpaired:
    assert int(r['before'])-int(r['after'])==int(r['saved'])
    assert int(r['ln_saved'])+int(r['ffn_saved'])+int(r['other_saved'])==int(r['saved'])
    assert int(by[r['control']]['total_cycles'])-int(by[r['run']]['total_cycles'])==int(r['saved'])
print('Historical paired',len(allpaired))
tile=[];windows=[];edges=[]
oldlab=ob.labels
def labels(name,addr,stack):
    if name=='dpi_ddr_write' and 0x8000<=addr<0x9040:return 'ddr_in','cmd_slot_external'
    return oldlab(name,addr,stack)
ob.labels=labels
for model in (506,507):
    keys=[f'D_6_COMBO_probe_phase10_{model}_20261218',f'HF_6_COMBO_probe_phase10_{model}_20261218']
    data=[]
    for key in keys:
        r=by[key]
        run=historical_path(next(x['path'] for x in attempts if x['run']==key))
        calls=ob.parse_calls((run/'stdout.log').read_text())
        a,z=int(r['start']),int(r['end'])
        host,names,leaves=ob.host_view(calls,a,z)
        # Only state transitions needed for the independent mutually exclusive window.
        events={'S':[]}
        with (run/'probe.trace').open() as f:
            for line in f:
                q=line.split()
                if q[1:2]==['S']:events['S'].append((int(q[0]),*(int(x,16) for x in q[2:])))
        mask,sf,mat,ev,stall=ob.state_view(events,a,z)
        ffn=sorted((x for x in allffn if x['run']==key),key=lambda x:int(x['first']))
        assert len(ffn)==64
        data.append((ffn,mask,sf,host,names,a))
        # Exact full FFN GEMM windows: includes matrix, stage, cmd/consume/guard.
        for g in (x for x in allgemm if x['run']==key and int(x['gelu'])+int(x['fused'])>0):
            u,w=int(g['start']),int(g['end']);sl=slice(u-a,w-a)
            act=mask[sl]&511
            dd=Counter()
            for n,c in zip(*np.unique(host[sl],return_counts=True)):
                cat,role,caller=names[int(n)]
                dd['host_'+(role if role!='service' else 'data_DDR')]+=int(c)
            assert sum(dd.values())==w-u
            windows.append(dict(run=key,layer=g['layer'],start=u,end=w,cycles=w-u,
                idle=int(np.count_nonzero(act==0)),matrix=int(np.count_nonzero(act&1)),
                sfu=int(np.count_nonzero(act&2)),dma=int(np.count_nonzero(act&32)),
                cp=int(np.count_nonzero(act&64)),**dd))
        # Eight projection/skip/result/next LN stage edges, with actual call scopes.
        if key==keys[1]:
            for g in (x for x in allgemm if x['run']==key and (int(x['index'])-(0 if model==506 else 1))%6 in (3,5) and int(x['layer']) in range(1,5)):
                u,w=int(g['start']),int(g['end'])
                residual=next(x for x in allphase if x['run']==key and int(x['opcode'])==52 and int(x['launch'])>=w)
                rz=int(residual['done'])
                ln=next(x for x in allphase if x['run']==key and int(x['opcode'])==56 and int(x['launch'])>rz)
                for t in alltraffic:
                    if t['run']!=key or not t['start'].isdigit():continue
                    ts,te=int(t['start']),int(t['end'])
                    if u<=ts<te<=w and t['direction']=='nma_rt_read_from_spad':role='projection_read'
                    elif w<=ts<te<=rz and 'nma_op_sfu_residual' in t['caller'] and t['direction']=='nma_rt_stage_to_spad':
                        role='residual_input'
                    elif rz<=ts<te<=int(ln['launch']) and 'nma_op_sfu_residual' in t['caller'] and t['direction']=='nma_rt_read_from_spad':role='residual_read'
                    elif rz<=ts<te<=int(ln['launch']) and 'ln' in t['caller'] and t['direction']=='nma_rt_stage_to_spad':role='next_ln_stage'
                    else:continue
                    edges.append(dict(model=model,layer=g['layer'],gemm=g['index'],role=role,**t))
    for i,(u,v) in enumerate(zip(data[0][0],data[1][0])):
        assert u['layer']==v['layer'] and u['length']==v['length']
        tile.append(dict(model=model,index=i,layer=u['layer'],length=u['length'],
                         old_first=u['first'],old_last=u['last'],new_first=v['first'],new_last=v['last'],
                         old_busy=u['busy'],new_busy=v['busy'],busy_saved=int(u['busy'])-int(v['busy']),
                         old_gap=u['gap'],new_gap=v['gap'],
                         read_saved=int(u['read_B'])-int(v['read_B']),write_saved=int(u['write_B'])-int(v['write_B'])))
    for r in data: assert len(r[0])==64
write('r4_tile_pairs',tile);write('r4_ffn_windows',windows);write('r4_edges',edges)
print('R4 review passed')
