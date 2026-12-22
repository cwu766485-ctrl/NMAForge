"""Integer event accounting and held-out batch calibration.
The deletion bound includes all measured exposed tail/gap/port waits. It
deliberately gives the prospective hardware zero replacement cost in the upper
bound. The scanned candidate estimates add replacement costs.
"""
import csv,json,math,sys,gzip
from pathlib import Path
from collections import defaultdict
def read(p):
    with (gzip.open(p,'rt') if p.suffix=='.gz' else p.open()) as f:return list(csv.DictReader(f))
def group(rows):
    assert len(rows)%16==0
    return [rows[i:i+16] for i in range(0,len(rows),16)]
def number(r,k):return int(r[k])
def body(g):return sum(number(r,'done')-number(r,'launch') for r in g)
def gaps(g):return sum(number(y,'launch')-number(x,'done') for x,y in zip(g,g[1:]))
def setup(g):return number(g[0],'launch')-number(g[0],'submit')
def tail(g):return number(g[-1],'consume')-number(g[-1],'done')
def exact(g):return number(g[-1],'consume')-number(g[0],'submit')
def wait(g):return sum(number(r,'port_wait') for r in g)
def no_mod(g):
    # Same ordered resource dependencies: slot publication before first
    # issue; sequential SFU starts after previous done; final consume after
    # last done. Preserve measured setup, service, gaps and completion.
    t=number(g[0],'submit')+setup(g)
    for i,r in enumerate(g):
        if i:t+=number(r,'launch')-number(g[i-1],'done')
        assert t==number(r,'launch')
        t+=number(r,'done')-number(r,'launch')
    t+=tail(g)
    assert t==number(g[-1],'consume')
    return t-number(g[0],'submit')
def run(out):
    from run_r3 import names
    from analyze import write
    rr={r['run']:r for r in read(out/'runs.csv')}
    allrows=defaultdict(list)
    for r in read(out/'sfu.csv'):allrows[r['run']].append(r)
    winner=json.loads((out/'winner.json').read_text())
    v=(names+['MACRO_REUSE','EXT_MACRO_REUSE'])[winner]
    result=[]
    # Fit only extra per-completion service on GPT S3; validate full ViT
    # and R2 LN B4. The arithmetic body and arbitration measured for each
    # input are retained. This does not predict new arbiter behavior.
    key=lambda p,c:f'probe_{p}_phase10_{c}_20261218'
    g2=group([r for r in allrows[key('S2',506)] if int(r['opcode'])==57])
    g3=group([r for r in allrows[key('S3',506)] if int(r['opcode'])==57])
    extra=round(sum(tail(y)-tail(x) for x,y in zip(g2,g3))/(16*15))
    errors=[]
    for c in (506,507):
        op=57 if c==506 else 50
        xs=group([r for r in allrows[key('S2',c)] if int(r['opcode'])==op])
        ys=group([r for r in allrows[key('S3',c)] if int(r['opcode'])==op])
        for i,(x,y) in enumerate(zip(xs,ys,strict=True)):
            predicted=setup(x)+15*112+body(x)+wait(y)-wait(x)+15*2+tail(x)+15*extra
            actual=no_mod(y);assert no_mod(x)==exact(x)
            e=predicted-actual
            if c==507:errors.append(abs(e))
            result.append(dict(model=rr[key('S3',c)]['model'],kind='batch_fit' if c==506 else 'batch_heldout',
                head=i,predicted=predicted,actual=actual,residual=e,original_replay=no_mod(y)))
    # Independent LN shape: R2 archived B3 (one submit/row) and B4.
    hist=defaultdict(list)
    for r in read(out/'r2_input/ln_rows.csv.gz'):
        if r['run'] in [f'probe_B{b}_phase10_{c}_20261218' for b in (3,4) for c in (506,507)]:hist[r['run']].append(r)
    for c in (506,507):
        xs=group(hist[f'probe_B3_phase10_{c}_20261218']);ys=group(hist[f'probe_B4_phase10_{c}_20261218'])
        for i,(x,y) in enumerate(zip(xs,ys,strict=True)):
            predicted=setup(x)+15*112+body(x)+wait(y)-wait(x)+15*2+tail(x)+15*extra
            actual=no_mod(y);errors.append(abs(predicted-actual))
            result.append(dict(model=c,kind='heldout_R2_LN',head=i,predicted=predicted,actual=actual,residual=predicted-actual,original_replay=no_mod(y)))
    error=sum(errors)
    for c in (506,507):
        model=rr[key(v,c)];total=number(model,'total_cycles')
        ext=v.startswith('EXT')
        macro='MACRO' in v
        # Macro already groups Softmax under one parent, so only LN can
        # benefit from replacing row descriptors. It shares LN with EXT or
        # S5b; use that measured counterpart for the LN timeline.
        reference=('EXT' if ext else 'S5b') if macro else v
        rows=allrows[key(reference,c)]
        groups=[]
        for op in ([56] if macro else [56,57 if c==506 else 50]):
            groups+=group([r for r in rows if int(r['opcode'])==op])
        count=len(groups)*15
        slot=32 if ext else 112
        slots=count*slot
        complete=sum(tail(g) for g in groups)
        removable_tail=sum(max(0,number(g[-1],'consume')-max(number(g[0],'consume'),number(g[-1],'done'))) for g in groups)
        gap=sum(gaps(g) for g in groups)
        ports=sum(wait(g) for g in groups)
        assert all(no_mod(g)==exact(g) for g in groups)
        macro_gap=macro_start=macro_finish=macro_list=macro_switches=0
        if macro:
            import re
            d=json.loads((out/'r3_derived'/(key(v,c)+'.json')).read_text())
            mg=group(d['macro_children'])
            macro_switches=len(mg)*15
            macro_gap=sum(y['launch']-x['done'] for g in mg for x,y in zip(g,g[1:]))
            macro_start=sum(g[0]['launch']-g[0]['parallel_decode'] for g in mg)
            macro_finish=sum(g[-1]['parent_cpl']-g[-1]['done'] for g in mg)
            log=next((out/'r3_runs'/key(v,c)).glob('try*/stdout.log')).read_text()
            lists=[int(x) for x in re.findall(r'\[R3_MACRO_LIST_USE\] list=(\d+) reused=0',log)]
            stage=[x for x in d['traffic'] if x['direction']=='nma_rt_stage_to_spad' and x['head']>=0 and x['addr'] in lists and x['bytes']==1024]
            assert len(stage)==len(lists)==4
            macro_list=sum(x['end']-x['start'] for x in stage)
        upper=slots+complete+gap+ports+macro_gap+macro_start+macro_finish+macro_list
        # Overstates benefit: entire last-done-to-consume interval, every
        # denied SFU request, and every gap removed. These intervals do not
        # overlap slot installation. Parent must retain one completion.
        for latency in (1,2,4,8):
            for parent_cost in (8,16,32,64):
                estimate=slots+removable_tail+gap+ports+macro_gap+macro_list-latency*(count+macro_switches)-parent_cost*(len(groups)+(16 if macro else 0))
                result.append(dict(model=model['model'],kind='conditional_row_command',baseline=v,Tsw=total,threshold=math.ceil(.05*total),
                    slots_removed=count,slot_cost=slot,exclusive_slot=slots,tail_all=complete,tail_extra=removable_tail,
                    gap=gap,ports=ports,macro_gap=macro_gap,macro_start=macro_start,macro_finish=macro_finish,macro_list=macro_list,upper=upper,row_switch=latency,parent_cost=parent_cost,conditional=estimate,
                    model_error=error,discounted=estimate-error,calibrated='existing batch; candidate arbitration unverified'))
    write(out/'replay.csv',result)
if __name__=='__main__':run(Path(sys.argv[1]))
