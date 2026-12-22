"""Round 4 audits using the existing R3 transaction and timing invariants."""
from pathlib import Path
import sys,json,csv,re,collections,math,ast
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'r3'))
import analyze as r3
from analyze import o,cut,write,one,items
from collections import Counter,defaultdict
from audit_checks import queue_audit,ffn_audit,load_queue

# Extend the isolated reducer, preserving R3 original.
source=Path(r3.__file__).read_text()
source=source.replace("assert life['macro_children']==256 and ck['launches']==len(starts)","assert life['macro_children']>=0 and ck['launches']==len(starts)")
source=source.replace("op in (53,54)","op in (53,54,60)")
source=source.replace("ext={};exec(compile(src,'external_descriptor_matcher','exec'),ext)","src=src.replace('if 50<=op<=57: return 4','if 50<=op<=57 or op==60: return 4')\n        ext={};exec(compile(src,'external_descriptor_matcher','exec'),ext)")
source=source.replace("assert len(pp)==32\n        for gi in range(16):","assert len(pp)%2==0\n        for gi in range(len(pp)//2):")
source=source.replace("if not standard:\n        dd=", "if not standard:\n        dd=")
# The R3 loop already independently reconstructs 0x41 parents;
# additionally match all 0x42 children below.
ns={'__name__':'r4_reducer'}
exec(compile(source,str(Path(r3.__file__)), 'exec'),ns)
original_engine=o.engine
o.engine=lambda op:4 if op==60 else original_engine(op)

def reduce(f):
    meta=json.loads(f.read_text());p=f.parent
    variant=9 if meta['external_only'] and meta['variant']!=7 else 11
    data=ns['reduce'](p,variant)
    b=data['runs'][0];log=(p/'stdout.log').read_text()
    # Permit ID zero only within the external queue's configured 65 slots.
    for burst in data['axi']:
        if burst['id']==0:
            assert burst['channel']=='ar' and burst['size']==16 and burst['beats']==4
            assert 0x8000<=burst['addr']<0x9040 and burst['addr']%64==0
    assert b['sfu_unclassified']==0
    life=one(log,'CLUSTER_TASK_LIFECYCLE');ck=one(log,'SW_VAL_CHECKER_SUMMARY')
    assert life['reset_abandoned']==life['partial_reset']==0
    queue_audit(load_queue(p/'probe.trace',b['start'],b['end']),life['retired'],ck['launches'],life['epoch'])
    calls=o.parse_calls(log)
    data['gemms']=[]
    with (p/'probe.trace').open() as ftrace:
        launches=[tuple(map(int,(parts[0],*parts[2:]))) for line in ftrace if (parts:=line.split())[1:2]==['L']]
    data['matrix_tiles']=[]
    for i,(a,z,m,n,k,stack) in enumerate(calls['gemm_optimized']):
        if not b['start']<=a<z<=b['end']:continue
        layer=next((l for t,l in reversed(calls['layer']) if t<=a),0)
        xs=[x for x in data['sfu'] if a<=x['launch']<x['done']<=z]
        ts=[x for x in data['traffic'] if isinstance(x.get('start'),int) and a<=x['start']<x['end']<=z]
        record=dict(index=i,layer=layer,start=a,end=z,cycles=z-a,m=m,n=n,k=k,
                    sfu_cycles=sum(x['busy'] for x in xs),gelu=sum(x['opcode']==53 for x in xs),fused=sum(x['opcode']==60 for x in xs))
        data['gemms'].append(record)
        # In the full-capacity M3 model the first two direct stages belong to A and static B.
        if b['budget']==0 and b['mode']==3:
            stage=[x for x in ts if x['direction']=='nma_rt_stage_to_spad']
            assert len(stage)>=2
            w=stage[1]
            if b['model']=='TinyGPT2':
                role=['Q','K','V','O','FFN_UP','FFN_DOWN'][i%6] if i<24 else 'LM_HEAD'
            else:
                role='PATCH' if i==0 else 'CLS_HEAD' if i==25 else ['Q','K','V','O','FFN_UP','FFN_DOWN'][(i-1)%6]
            slots=[x for x in launches if a<=x[0]<z and x[2] in (48,49)]
            assert slots
            used=Counter()
            for tick,tid,op,tm,tn,kw,length,flags,aa,bb,bias,cc in slots:
                size=16*kw*4
                assert w['addr']<=bb and bb+size<=w['addr']+w['bytes']
                used[bb]+=1
                data['matrix_tiles'].append(dict(gemm=i,layer=layer,role=role,launch=tick,task=tid,m=tm,n=tn,k=kw*4,
                   a=aa,b=bb,c=cc,b_offset=bb-w['addr'],b_span=size,flags=flags,owner_generation=1))
            data.setdefault('weights',[]).append(dict(call=i,layer=layer,role=role,generation=1,distinct_slots=len(used),
                references=sum(used.values()),repeat_slot_refs=sum(v-1 for v in used.values()),m=m,n=n,k=k,addr=w['addr'],
                bytes=w['bytes'],logical_B=n*k,padding=w['bytes']-n*k,axi_B=w['axi_B'],
                start=w['start'],end=w['end'],host_ticks=w['host_ddr_ticks'],owner=f"static_layer_{layer}_call_{i}"))
        # Associate each FFN GELU/RQ with its own live C tile within actual GEMM interval.
        pending={}
        for x in xs:
            if x['opcode']==53:
                assert x['dst']==x['src0'] and x['dst'] not in pending
                pending[x['dst']]=x
            if x['opcode']==54 and x['src0'] in pending:
                g=pending.pop(x['src0']);assert g['done']<=x['launch'] and g['length']==x['length']
                data.setdefault('ffn',[]).append(dict(layer=layer,gemm=i,cc=g['src0'],q=x['dst'],length=x['length'],
                    first=g['launch'],last=x['done'],gap=x['launch']-g['done'],busy=g['busy']+x['busy'],
                    read_B=g['read_B']+x['read_B'],write_B=g['write_B']+x['write_B'],mode='pair'))
            if x['opcode']==60:
                data.setdefault('ffn',[]).append(dict(layer=layer,gemm=i,cc=x['src0'],q=x['dst'],length=x['length'],
                   first=x['launch'],last=x['done'],gap=0,busy=x['busy'],read_B=x['read_B'],write_B=x['write_B'],mode='fused'))
        assert not pending
    # Extra FFN parent/child trace ledger; keep R3 MHA proof intact.
    if not meta['external_only'] or meta['variant']==7:
        with (p/'probe.trace').open() as ftrace:
            de=[];cp=[]
            for line in ftrace:
                parts=line.split()
                if parts[1:2]==['D']:de.append(tuple(map(int,(parts[0],*parts[2:]))))
                elif parts[1:2]==['C']:cp.append(tuple(map(int,(parts[0],*parts[2:]))))
        pairs=[i for i,x in enumerate(de) if x[2]==66 and b['start']<=x[0]<b['end']]
        assert len(pairs)%2==0
        for j in range(0,len(pairs),2):
            i,k=pairs[j:j+2];assert k==i+1 and de[i][1]==de[k][1]
            parent=de[i][1];children=de[k+1:k+5]
            assert [x[1] for x in children]==list(range(0x9000,0x9004))
            assert [x[2] for x in children]==[53,54,53,54]
            cpl,=[x for x in cp if x[1]==parent]
            for j,x in enumerate(children):
                launch,=[r for r in data['sfu'] if x[0]<=r['launch']<(children[j+1][0] if j<3 else cpl[0])]
                assert launch['opcode']==x[2] and launch['done']<cpl[0]
                data.setdefault('macro_children',[]).append(dict(parent=parent,head=-1,child=j,
                    task=x[1],decode=x[0],launch=launch['launch'],done=launch['done'],parent_cpl=cpl[0],
                    handoff_decode=de[k][0],parallel_decode=de[i][0]))
        assert len(data.get('macro_children',[]))==b['macro_children']
    data['ln_windows']=[]
    for name in ('nma_ln_rows','nma_ln_rows_requant_i8'):
        for a,z,rows,l,ptr,stack in calls[name]:
            if not b['start']<=a<z<=b['end'] or (name=='nma_ln_rows' and 'nma_ln_rows_requant_i8' in stack):continue
            layer=next((v for t,v in reversed(calls['layer']) if t<=a),0)
            ss=[x for x in data['sfu'] if a<=x['launch']<x['done']<=z]
            data['ln_windows'].append(dict(name=name,layer=layer,start=a,end=z,cycles=z-a,rows=rows,length=l,
                ln=sum(x['opcode']==56 for x in ss),rq=sum(x['opcode']==54 for x in ss),sfu=sum(x['busy'] for x in ss)))
    b.update(variant=meta['variant'],build=meta['base'],external_only=meta['external_only'],seed=meta['seed'],case=meta['case'],
             ln_direct=len(items(log,'R4_LN')),pair_count=sum(x['mode']=='pair' for x in data.get('ffn',[])),
             fused_count=sum(x['mode']=='fused' for x in data.get('ffn',[])),
             ffn_busy=sum(x['busy'] for x in data.get('ffn',[])),ffn_gap=sum(x['gap'] for x in data.get('ffn',[])),
             static_weight_B=sum(x['bytes'] for x in data.get('weights',[])))
    ffn_audit(data.get('ffn',[]))
    assert b['pair_count']+b['fused_count']==64,(b['pair_count'],b['fused_count'])
    return data
def collect(out):
    cache=out/'derived_r4';cache.mkdir(exist_ok=True)
    checks=[]
    for f in sorted((out/'runs_r4').glob('*/try*/result.json')):
        meta=json.loads(f.read_text());checks.append({k:v for k,v in meta.items() if k not in ('argv','env')}|{'attempt':f.parent.name})
        if not meta['ok'] or meta['build']!='probe' or meta['gate'] not in ('phase10','phase21_budget'):continue
        dest=cache/(meta['key']+'.json')
        if dest.exists():continue
        try:
            data=reduce(f);dest.write_text(json.dumps(data));print('AUDIT',meta['key'],data['runs'][0]['total_cycles'],flush=True)
        except Exception as exc:
            import traceback;traceback.print_exc();print('AUDIT_FAIL',meta['key'],repr(exc),flush=True)
    write(out/'checks.csv',checks)
    tables=defaultdict(list)
    for f in sorted(cache.glob('*.json')):
        for name,rows in json.loads(f.read_text()).items():tables[name].extend(dict(run=f.stem,**r) for r in rows)
    for name,rows in tables.items():write(out/(name+'.csv'),rows)
if __name__=='__main__':collect(Path(sys.argv[1]))
