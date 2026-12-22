from pathlib import Path
from collections import defaultdict,Counter
import csv,json,math,os,re,hashlib
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'r4'))
from analyze_r4 import one,items,write
o=Path(os.environ['OUT'])
attempts=[];models=[];layers=[];sessions=[];fail=[];raw=[]
by={}
for f in sorted((o/'runs_r5').glob('*/try*/result.json')):
    m=json.loads(f.read_text());p=f.parent;txt=(p/'stdout.log').read_text()
    info={k:v for k,v in m.items() if k not in ('argv','env')}
    info.update(attempt=p.name,path=str(p),**{k.lower():','.join(re.findall(r'UVM_'+k+r'\s*:\s*(\d+)',txt)) for k in ('WARNING','ERROR','FATAL')})
    attempts.append(info)
    if not m['ok']:fail.append(info)
    else:by[m['key']]=m
    if m['ok'] and m['gate'] in ('phase10','phase21_budget'):
        r=info|one(txt,'PHASE10_BASELINE')|one(txt,'PHASE10_RUNTIME')|one(txt,'SW_VAL_MATRIX_TELEMETRY')|one(txt,'V21_POLICY')|one(txt,'CLUSTER_TASK_LIFECYCLE')
        pp=items(txt,'R5_POLICY')
        r['effective']=pp[0]['effective'] if pp else 0
        r['wide']=len(items(txt,'R5_WIDE'));r['residual']=len(items(txt,'R5_RESIDUAL'))
        assert r['cpu_macs' if 'cpu_macs' in r else 'sw_cpu_macs']==0
        assert len(items(txt,'PHASE10_LAYER_PASS'))==4
        models.append(r)
        for q in items(txt,'PHASE10_LAYER_PASS'):layers.append(dict(run=m['key'],**q))
    if m['ok'] and m['gate'] in ('r5_weight_model','r4_weight_model'):
        for tag in ('R4_WEIGHT_MODEL','R4_WEIGHT_MODEL_PREFIX','R4_WEIGHT_MODEL_END','R4_WEIGHT_OWNER','R5_POLICY'):
            for q in items(txt,tag):sessions.append(dict(run=m['key'],r5=m['r5'],case=m['case'],tag=tag,**q))
def key(spec):
    v,c,seed,gate,b,ext,base,f,*r5=spec
    return f'R5{r5[0] if r5 else 0}_{base}{"F" if f else ""}_{v}_{"EXT" if ext else "COMBO"}_{b}_{gate}_{c}_{seed}'
expected=[key(json.loads(s)) for s in (o/'expected_r5.jsonl').read_text().splitlines()]
missing=sorted(set(expected)-set(by))
negative=json.loads((o/'intentional_negative.json').read_text()) if (o/'intentional_negative.json').exists() else []
intentional={r['run']+'/'+r['attempt'] for r in negative}
status=dict(intentional_negative=negative,unresolved_failed_attempts=[x['key']+'/'+x['attempt'] for x in fail if x['key']+'/'+x['attempt'] not in intentional and x['key'] not in by],attempts=len(attempts),successful_attempts=sum(x['ok'] for x in attempts),
   successful_keys=len(by),expected_unique=len(set(expected)),missing=missing,
   failed_attempts=[x['key']+'/'+x['attempt'] for x in fail])
(o/'acceptance.json').write_text(json.dumps(status,indent=2))
write(o/'all_attempts.csv',attempts);write(o/'model_results.csv',models);write(o/'layers.csv',layers);write(o/'sessions.csv',sessions)
# Explicit comparisons within an identical gate/seed/queue/budget/measurement.
index={(r['base'],r['build'],r['gate'],r['case'],r['seed'],r['external_only'],r['r5'],r['fuse'],r['variant']):r for r in models}
paired=[]
def pair(label,a,b):
    assert a['case']==b['case'] and a['seed']==b['seed'] and a['gate']==b['gate']
    ca,cb=int(a['total_cycles']),int(b['total_cycles'])
    paired.append(dict(label=label,model=b['model'],case=b['case'],seed=b['seed'],gate=b['gate'],before=a['key'],after=b['key'],
       cycles_before=ca,cycles_after=cb,saved=ca-cb,pct=100*(ca-cb)/ca,speedup=ca/cb,
       f_ratio_for_5pct=cb/(.95*ca),dma_in_saved=int(a['dma_read_bytes'])-int(b['dma_read_bytes']),
       dma_out_saved=int(a['dma_write_bytes'])-int(b['dma_write_bytes']),matrix_launch_saved=int(a['matrix_launches'])-int(b['matrix_launches']),
       effective=b['effective'],highwater_before=a['spad_highwater'],highwater_after=b['spad_highwater']))
for c in (506,507):
    ctrl=index.get(('R5','probe','phase10',c,20261218,False,0,True,6))
    if ctrl:
        for v in range(1,7):
            b=index.get(('R5','probe','phase10',c,20261218,False,v,True,6))
            if b:pair('R5_0 -> R5_'+str(v),ctrl,b)
    for u,v in [(0,1),(1,2),(2,3),(0,4),(3,5),(5,6)]:
        a=index.get(('R5','probe','phase10',c,20261218,False,u,True,6));b=index.get(('R5','probe','phase10',c,20261218,False,v,True,6))
        if a and b:pair(f'R5_{u} -> R5_{v}',a,b)
for k,b in index.items():
    base,kind,gate,c,seed,ext,v,f,variant=k
    if base=='R5V3' and v==6 and f:
        a=index.get((base,kind,gate,c,seed,ext,0,True,variant))
        off=index.get((base,kind,gate,c,seed,ext,6,False,variant))
        if a:pair('best vs H1',a,b)
        if off:pair('independent fusion',off,b)
write(o/'performance_pairs.csv',paired)
# Mechanism ledger uses producer completion before residual input staging,
# so reused SPAD addresses from a preceding GEMM cannot be double-counted.
if (o/'edges.csv').exists():
    edge=defaultdict(Counter)
    for x in csv.DictReader((o/'edges.csv').open()):
        edge[x['run']][x['edge']]+=int(x['bytes'])
    er=[]
    for c in (506,507):
        a=f'R50_R5F_6_COMBO_probe_phase10_{c}_20261218'
        z=f'R56_R5F_6_COMBO_probe_phase10_{c}_20261218'
        if a not in edge or z not in edge:continue
        for role in ('initial_hidden_stage','skip_stage','projection_stage','ln_input_stage','projection_read','residual_read'):
            er.append(dict(case=c,role=role,before=edge[a][role],after=edge[z][role],saved=edge[a][role]-edge[z][role]))
        assert sum(edge[a][k]-edge[z][k] for k in ('initial_hidden_stage','skip_stage','projection_stage','ln_input_stage'))==98304
        assert sum(edge[a][k]-edge[z][k] for k in ('projection_read','residual_read'))==49152
    write(o/'dataflow_edges_summary.csv',er)
# Clean/probe must match numerical-facing and measured counters, not runtime wall time.
clean_comparison=[]
for k,r in index.items():
    if k[1]!='clean':continue
    q=index.get((k[0],'probe',*k[2:]))
    if not q:continue
    fields=['total_cycles','dma_read_bytes','dma_write_bytes','matrix_busy','matrix_mac_cycles','sw_useful_macs','sw_issued_macs','sw_cpu_macs','spad_highwater','outputs','matrix_launches','matrix_retired','launch_shape_macs','retired_shape_macs','mmio_reads','mmio_writes','guarded','budget']
    changed=[x for x in fields if r[x]!=q[x]]
    assert not changed,(r['key'],q['key'],changed)
    clean_comparison.append(dict(clean=r['key'],probe=q['key'],cycles=r['total_cycles'],verdict='PASS'))
write(o/'clean_probe.csv',clean_comparison)
# Closed, labelled model sensitivity; no double counting overlapping DUT work.
if (o/'host_dut.csv').exists():
    service=defaultdict(Counter)
    for x in csv.DictReader((o/'host_dut.csv').open()):
        if x['category'] not in ('poll','delay','unknown'):
            service[x['run']]['all']+=int(x['cycles'])
            if int(x['mask'])==0:service[x['run']]['exposed']+=int(x['cycles'])
    sens=[]
    for r in models:
        if r['key'] not in service:continue
        for scale in (.5,1.,2.):
            t=int(r['total_cycles']);v=service[r['key']]
            sens.append(dict(run=r['key'],factor=scale,observed=t,all_service=v['all'],idle_service=v['exposed'],
                model_exposed=t+(scale-1)*v['exposed'],model_gross=t+(scale-1)*v['all']))
    write(o/'host_sensitivity.csv',sens)
print(json.dumps(status))
