"""Reconstruct slot lifetimes, classify exposed service and replay relative intervals."""
from collections import Counter,defaultdict
import numpy as np
from bisect import bisect_left,bisect_right

def explain(data,states,basic,roles,start,end,leaves,names):
    from analyze import scenario
    c=data['cases'][0]
    rec=data['descriptor_timeline']
    mask=states[0]
    byop=defaultdict(list)
    bybatch=Counter()
    dma_by_op=defaultdict(list)
    readback=defaultdict(list)
    for d in data['dma']: dma_by_op[d['op_index']].append(d)
    for r in data['stages']:
        if r['direction']=='out': readback[r['op_index']].append(r)
    for d in rec:
        byop[d['op_index']].append(d)
        bybatch[d['submit']]+=1
    for n,frequency in sorted(Counter(bybatch.values()).items()):
        data['batches'].append(dict(size=n,count=frequency))
    c['doorbells']=sum(x['calls'] for x in data['host_calls'] if x['role']=='doorbell')
    assert c['doorbells']==len({x['doorbell'] for x in rec if x['doorbell']})
    c['submit_max']=max(bybatch.values())
    c['engine_wait']=int(np.count_nonzero(mask&8192))
    c['qdma_busy']=sum(d['busy'] for d in data['dma'] if d['queued'])
    c['direct_busy']=c['dma_busy']-c['qdma_busy']
    c['denied_matrix']=sum(d.get('denied',0) for d in data['spad_grants'] if d['port'] in ('banked','line'))
    c['denied_dma']=sum(d.get('denied',0) for d in data['spad_grants'] if d['port'].startswith('dma'))
    c['busy_kv']=int(np.count_nonzero(mask&16))
    c['old_c_responses']=c['old_c_B']//16
    c['mat_pf_wait']=sum(x['pf_wait'] for x in data['matrix_fsm'])
    c['qdma_B']=sum(d['bytes'] for d in data['dma'] if d['queued'])
    c['direct_B']=sum(d['bytes'] for d in data['dma'] if not d['queued'])
    c['stage_repeated']=sum(x['cycles'] for x in data['ln_inputs'] if x['row'] and x['role']!='X')
    assert sum(x['bytes'] for x in data['ln_inputs'] if x['row'] and x['role']!='X')==69120
    # Relative order is independent of absolute simulation origin.
    marks={start,end}
    edges=[]
    def chain(seq):
        seq=list(seq)
        marks.update(seq)
        assert all(start<=u<=v<=end for u,v in zip(seq,seq[1:]))
        edges.extend(zip(seq,seq[1:]))
    chain(t for u,v,*_ in leaves for t in (u,v))
    for d in rec:
        chain(d[k] for k in 'submit slot_end publish fetch decode issue launch done cpl_start retire visible consume'.split())
    for eng in {x['engine'] for x in rec}:
        chain(t for x in rec if x['engine']==eng for t in (x['launch'],x['done']))
    chain(t for d in data['dma'] for t in (d['start'],d['done']))
    chain(t for d in data['api'] for t in (d['start'],d['end']))
    qevents={r['qdma']:r for r in data['events']}
    for api in data['api']:
        idx=api['op_index']
        if 'gemm' not in api['api']: continue
        items=byop[idx]
        tiles=[]
        for d in items:
            if d['op']!=48: continue
            if not d['flags']&128: tiles.append([])
            if tiles[-1]:
                assert tiles[-1][-1]['dst']==d['dst']
                chain([tiles[-1][-1]['done'],d['launch']])
            tiles[-1].append(d)
        outputs=readback[idx]
        assert len(tiles)==len(outputs)
        post=[r for r in items if r['op']==54]
        gelu=[r for r in items if r['op']==53]
        assert not gelu or len(gelu)==len(tiles)
        assert len(post)==(len(tiles) if api['api']=='int8_gemm_post' else 0)
        prior={}
        for j,(tile,out) in enumerate(zip(tiles,outputs)):
            first,last=tile[0],tile[-1]
            caddr=last['dst']
            links=[last['done'],last['consume']]
            if gelu:
                g=gelu[j]
                assert g['src0']==g['dst']==caddr
                links.extend([g['submit'],g['done'],g['consume']])
            if post:
                rq=post[j]
                assert rq['src0']==caddr and rq['dst']==out['addr']
                links.extend([rq['submit'],rq['done'],rq['consume']])
            else: assert caddr==out['addr']
            links.extend([out['start'],out['end']])
            chain(links)
            if caddr in prior: chain([prior[caddr],first['submit']])
            prior[caddr]=out['end']
            if j and post: chain([outputs[j-1]['end'],post[j]['submit']])
            entry=dict(op_index=idx,tile=j,first=first['seq'],last=last['seq'],parts=len(tile),
                c=caddr,finish=last['done'],consumed=last['consume'],gelu=gelu[j]['seq'] if gelu else None,
                requant=post[j]['seq'] if post else None,y=out['addr'],readback=out['start'],reusable=out['end'])
            if first['wait']:
                q=rec[first['seq']-1]
                evt=qevents[q['seq']]
                dma,=[x for x in dma_by_op[idx] if q['launch']<=x['start']<q['done']]
                assert dma['queued'] and dma['spad']==q['dst']
                chain([q['launch'],dma['start'],dma['done'],q['done'],evt['visible'],first['issue'],first['launch']])
                if j>=2: chain([outputs[2*(j//2)-1]['end'],q['submit']])
                evt.update(dma_start=dma['start'],dma_done=dma['done'],last_matrix=last['seq'],
                    clear_seen=first['launch'],tile_done=last['done'],readback_done=out['end'])
                entry.update(qdma=q['seq'],b=q['dst'])
            data['tiles'].append(entry)
    # Unique cut points form an ordered interval graph. Shared intervals are paid once.
    nodes=np.array(sorted(marks))
    replay=start+np.r_[0,np.cumsum(np.diff(nodes))]
    assert np.array_equal(nodes,replay) and replay[-1]-start==c['total_cycles']
    data['replay'].append(dict(nodes=len(nodes),edges=len(edges),cycles=int(replay[-1]-start),
        max_error=int(abs(nodes-replay).max()),carry_in=0,carry_out=0))
    # Exposed, isolated direct DMA. Drop whole 9-cycle empty polls only.
    polls=[a for a,b,k,x,y in leaves if names[k]==('read','dma_status','poll_dma_done')]
    samples=[]
    for d in data['dma']:
        if d['queued']: continue
        u,v=d['start'],d['done']
        assert not np.any(mask[u-start:v-start]&479)
        periods=np.diff(polls[bisect_left(polls,u):bisect_right(polls,v)])
        if len(periods) and np.all(periods==periods[0]):
            samples.append((d['busy'],int(periods[0]),len(periods)))
    for pct in [0,25,50,100]:
        saved=sum(period*min(n,(busy*pct)//(100*period)) for busy,period,n in samples)
        scenario(data,'hw_direct_dma',pct,end-start,saved,c['direct_busy'],sum(x[0] for x in samples),len(samples))
    # Exclusive idle causes. Avoid attributing anything to an idle engine alone.
    labels=np.zeros(len(mask),np.uint8)
    for r in rec:
        labels[r['submit']-start:r['publish']-start]=1
        labels[r['done']-start:r['consume']-start]=2
    labels[mask&2048!=0]=3
    labels[mask&8192!=0]=4
    labels[mask&4096!=0]=5
    labels[mask&16384!=0]=6
    active=(mask&511)!=0
    for label,reason in enumerate(['other_unpublished','pre_publish','completion_to_consume',
            'published_not_running','engine_wait','dependency','cpl_full']):
        sel=(labels==label)&~active
        data['idle_causes'].append(dict(reason=reason,cycles=int(sel.sum())))
    assert sum(d['cycles'] for d in data['idle_causes'])==c['all_idle']
