from reduce import *
import csv,gzip
from itertools import chain

def write(path,rows):
    fields=list(dict.fromkeys(k for row in rows for k in row))
    if not fields:fields=['run','try','reason']
    with (gzip.open if path.suffix=='.gz' else open)(path,'wt',newline='') as f:
        w=csv.DictWriter(f,fieldnames=fields,restval='N/A')
        w.writeheader()
        for row in rows:w.writerow({k:'N/A' if v is None else v for k,v in row.items()})

def agree(left,right,fields):
    assert len(left)==len(right)>0
    for x,y in zip(left,right):
        for k in fields.split():assert x[k]==y[k],(k,x[k],y[k])

def pairs(runs,tables):
    groups=defaultdict(dict)
    for key,t in runs.items():
        b,v,g,c,s=split(key)
        fields=groups[(g,c,s)]
        assert v not in fields
        fields[v]=t
    for (g,c,s),group in groups.items():
        assert 0 in group and 2 in group
        best=min(group,key=lambda i:group[i]['runs'][0]['total_cycles'])
        main=g=='phase10' and c in [506,507] and s==seed
        if main:assert set(group)==set(range(6))
        contrasts=[(0,1),(1,2),(0,2),(2,5),(5,3),(2,3),(3,4),(0,4),(0,best)]
        t0=group[0]['runs'][0]['total_cycles']
        for i,j in dict.fromkeys(contrasts):
            if i not in group or j not in group:continue
            left,right=group[i],group[j]
            x,y=left['runs'][0],right['runs'][0]
            agree([x],[y],'model mode policy threshold seed guarded budget descriptors completions matrix_launches sw_useful_macs sw_issued_macs M2 M3 M4 dma_write_bytes')
            agree(left['ln_groups'],right['ln_groups'],'group layer gh bh rows len eps has_beta')
            if (i,j) in [(1,2),(2,5),(3,4)]:
                agree(left['ln_groups'],right['ln_groups'],'count cursor limit objects allocations block src0 src1 bias dst')
                agree(left['ln_rows'],right['ln_rows'],'seq task op flags length src0 src1 bias dst')
                agree([x],[y],'guards validation_ticks X_calls Y_calls')
            if i==1 and j==2:
                assert x['dma_read_bytes']-y['dma_read_bytes']==69120
                assert x['direct']-y['direct']==270
                assert x['DDR']-y['DDR']==34560
            old=x['total_cycles']
            new=y['total_cycles']
            diff=old-new
            info=dict(run=task(j,c,g,s),control=task(i,c,g,s),contrast=variants[i]+'-'+variants[j],
                      is_best=int(j==best),before=old,after=new,saved=diff,relative_pct=100*diff/old,pp=100*diff/t0,
                      speedup=t0/new,ratio_R1=diff/79650 if main and (i,j)==(1,2) else None)
            for field in 'DDR delay poll other_mmio guard unknown dma_busy sfu cp idle ln_cycles params_calls params_bytes direct ar ar_beats guards validation_ticks'.split():
                info['d_'+field]=x[field]-y[field]
            assert sum(info['d_'+k] for k in 'DDR delay poll other_mmio guard unknown'.split())==diff
            info['outside_ln']=diff-info['d_ln_cycles']
            tables['paired'].append(info)
            for f,h in zip(left['layers'],right['layers'],strict=True):
                tables['layer_delta'].append(dict(run=info['run'],control=info['control'],layer=h['layer'],
                    saved=f['cycles']-h['cycles'],ddr_saved=f['DDR']-h['DDR'],idle_saved=f['idle']-h['idle']))
        if main:
            seq=[group[i]['runs'][0]['total_cycles'] for i in (0,1,2,5,3,4)]
            assert sum(x-y for x,y in zip(seq,seq[1:]))==t0-seq[-1]

def directed(p,v,c,log):
    dots=items(log,'R2_DOT')
    assert [d['rows'] for d in dots]==[16,2,17,15,1,16] and totals(dots,'words')==4288
    groups=items(log,'R2_GROUP')[-6:]
    assert len(set(g['gh'] for g in groups))==6 and len(set(g['gamma'] for g in groups))==1
    life=one(log,'CLUSTER_TASK_LIFECYCLE')
    ck=one(log,'SW_VAL_CHECKER_SUMMARY')
    assert life['golden_skips']==life['unmatched_completions']==life['duplicate_descriptors']==0
    assert ck['err_cpls']==int(c==2)
    assert life['golden_checks']==life['id_matched']==ck['launches']==67
    assert life['descriptors']==life['retired']==ck['completions']==67+int(c==2)
    r={'verified_words':4288,**ck,**life}
    if c in (1,2):
        fault=one(log,'R2_INJECT')
        rec=one(log,'R2_RECOVER')
        assert fault['test']==c and fault['fault']==fault['hit']==1 and rec['old']!=rec['new'] and rec['stale_rejected']==1
        r.update(fault,**rec)
        raw=defaultdict(list)
        for line in (p/'probe.trace').read_text().splitlines()[1:]:
            t,tag,*args=line.split()
            if tag in ('Q','D','I','L','C','T','M','r'):
                raw[tag].append((int(t),*map(int,args)))
        launches=[x[1] for x in raw['L']]
        cpls=[x[1] for x in raw['C']]
        assert len(launches)==67 and cpls[int(c==2):]==launches
        if c==2:
            assert int(fault['status'])==-5 and cpls[0]==raw['D'][0][1]==1
            abort,=map(int,re.findall(r'R1 (\d+) \+dpi_write32_checked 164 1 0',log))
            assert raw['Q'][0][0]<abort<raw['C'][0][0]<raw['L'][0][0]
            assert raw['Q'][0][1]==(16 if v==4 else 1)
            r.update(published=raw['Q'][0][0],abort=abort,abort_id=cpls[0],abort_cpl=raw['C'][0][0],fresh_id=launches[0])
        else:
            assert int(fault['status'])==-8 and fault['ddr']>0
            error,=[x for x in raw['r'] if x[-1]]
            assert error[-1]==2 and raw['M'][1][0]<error[0]<raw['M'][2][0]<raw['L'][0][0]
            r.update(gamma_error_tick=error[0],rresp=error[-1],fresh_id=launches[0])
    else:
        assert ck['launches']==ck['completions']==life['golden_checks']==life['id_matched']==67
        _,e,_,_,_,_=obs.transactions(p/'probe.trace')
        assert len(e['L'])==len(e['C'])==len(e['T'])==67 and [x[1] for x in e['L']]==[x[1] for x in e['C']]
        r['queue_size']=e['Q'][0][-1]
        r['wraps']=sum(x[1]<y[1] for x,y in zip(e['Q'][1:],e['Q']))
        r['axi_stall_edges']=sum(bool(x[-1]) for x in e['S'])
        if c==3:assert r['queue_size']==5 and r['wraps']>=13
    return r

def collect(out):
    plans=json.loads((out/'expected.json').read_text())
    wins=json.loads((out/'winners.json').read_text())
    assert 'fault' in plans
    core=set(wins+[0,1,2])
    expected={task(v,c) for c in (506,507) for v in range(6)}
    expected.update(task(v,c) for v in core for c in (526,527))
    expected.update(task(v,c,s=s) for v in core for c in (506,507) for s in [seed+1,seed+2])
    expected.update(task(v,c,b='clean') for v in wins for c in (506,507))
    expected.update(task(v,c,'phase21_budget') for v in set(wins+[0,2]) for c in (4,5,6,7,10,11))
    expected.update(task(v,0,'r2_ln') for v in range(6))
    expected.update(task(v,c,'r2_ln') for v in (2,4) for c in (1,2,3))
    assert set(chain.from_iterable(plans.values()))==expected
    keys=list(chain.from_iterable(plans.values()))
    assert len(keys)==len(set(keys))
    assert set(keys)=={d.name for d in (out/'runs').iterdir() if d.is_dir()}
    byrun={}
    results={}
    tables=defaultdict(list)
    archive=out/'minimal'
    archive.mkdir(exist_ok=True)
    def evidence(key,log):
        selected=[line for line in log.splitlines() if re.search(r'\[(?:PHASE10_|V21_POLICY|PHASE11_OBS|SW_VAL_|R2_|DMA_PREDICTOR_SUMMARY|DESC_PREDICTOR_SUMMARY|CLUSTER_TASK_LIFECYCLE)|UVM_(WARNING|ERROR|FATAL)\s*:',line)]
        (archive/(key+'.txt')).write_text('\n'.join(selected)+'\n')
    for c in (506,507):
        path=out/'original'/f'phase10_case{c}'/'stdout.log'
        k='original_'+str(c)
        assert r1.summary(path)==r1.summary(passed(out,task(0,c))/'stdout.log')
        log=checked_log(path)
        model_check(log,3,['TinyGPT2','TinyViT'][c%2])
        evidence(k,log)
        tables['checks'].append(dict(run=k,verdict='PASS',kind='PIN',variant='PIN',effective='PIN',
            gate='phase10',case=c,seed=seed,build='original',attempt='try01',model=one(log,'PHASE10_BASELINE')['model'],
            guarded=1,threshold=256,mode=3,policy=5,budget=0,block=1,rc=0,W=0,E=0,F=0,
            total_cycles=one(log,'PHASE10_BASELINE')['total_cycles']))
    for key in keys:
        b,v,g,c,s=split(key)
        path=out/'runs'/key
        p=passed(out,key)
        for t in sorted(path.glob('try*')):
            f=t/'result.json'
            r=json.loads(f.read_text()) if f.exists() else dict(ok=False,rc='incomplete')
            info=dict(run=key,attempt=t.name,rc=r['rc'],passed=r['ok'],elapsed=r.get('elapsed'),retry=t.name!='try01')
            tables['attempts'].append(info)
            if not r['ok']:tables['failures'].append(info)
        assert p,key
        log=checked_log(p/'stdout.log')
        evidence(key,log)
        assert one(log,'R2_POLICY')['variant']==v
        cmd=json.loads((p/'result.json').read_text())
        assert cmd['rc']==0 and cmd['variant']==v and cmd['key']==key
        assert cmd['argv'][0]==str(out/b/'simv_sw_val')
        assert all(arg in cmd['argv'] for arg in (f'+SW_SEED={s}',f'+ntb_random_seed={s}',f'+SW_CASE={c}',f'+SW_TEST={g}'))
        check=dict(run=key,verdict='PASS',kind=g,W=0,E=0,F=0,rc=0)
        byrun[key]=dict(run=key,variant=variants[v],effective=variants[v],gate=g,case=c,seed=s,attempt=p.name,build=b)
        if g=='r2_ln':
            byrun[key].update(model='LN',guarded=1,threshold=256,mode=3,policy=5,budget=0,
                block=','.join(str(x['block']) for x in items(log,'R2_PREFLIGHT')) or 1)
            tables['directed'].append(dict(run=key,**directed(p,v,c,log)))
            check['injection']={1:'gamma DMA',2:'timeout/abort',3:'wrap',0:'none'}[c]
        else:
            if b=='probe':
                cache(out,key)
                data=json.loads((out/'derived'/(key+'.json')).read_text())
                results[key]=data
                from ports import contention
                data["ln_contention"]=contention(p/"probe.trace", data["ln_rows"])
                rr=data['runs'][0]
                for name,rows in data.items():tables[name].extend(dict(run=key,**x) for x in rows)
                for f in (.5,1,2):
                    tables['sensitivity'].append(dict(run=key,ddr_factor=f,arithmetic=rr['total_cycles']+(f-1)*rr['DDR']))
            else:
                ref=task(v,c,g,s)
                assert r1.summary(p/'stdout.log')==r1.summary(passed(out,ref)/'stdout.log')
                rr=results[ref]['runs'][0]
            for field in 'model guarded threshold mode policy budget block'.split():byrun[key][field]=rr[field]
            for field in 'total_cycles golden matched qdma descriptors completions outputs sw_cpu_macs sw_useful_macs sw_issued_macs'.split():check[field]=rr[field]
        tables['checks'].append(check)
    pairs(results,tables)
    assert set(wins)=={min(range(6),key=lambda i:results[task(i,c)]['runs'][0]['total_cycles']) for c in (506,507)}
    for c in [506,507]:
        rr=results[task(0,c)]['runs'][0]
        for name,expected in dict(total_cycles=[1083312,1067677],idle=[642549,631881],matrix=[42624,40262],
                sfu=[188049,190462],dma_busy=[155945,152617],DDR=[293632,288448],old_c_B=[0,0]).items():
            assert rr[name]==expected[c%2],name
    tables.setdefault('failures',[])
    for name,rows in tables.items():
        write(out/(name+('.csv.gz' if name in ('ln_rows','sfu_phases_raw') else '.csv')),
              [{**byrun.get(x['run'],{}),**x} for x in rows])
    print('PASS',len(tables['checks']),'probe model',len(results),'failed attempts',len(tables['failures']))
if __name__=='__main__':collect(Path(sys.argv[1]))
