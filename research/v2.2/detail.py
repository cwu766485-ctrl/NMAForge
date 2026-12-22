"""Secondary tables built from the verified one-run ledgers."""
from collections import Counter,defaultdict
from pathlib import Path
from compare import load,write
import sys,numpy as np

def detail(out,runs):
    tables=defaultdict(list)
    for name,data in runs.items():
        c=data['cases'][0]
        add=lambda table,**row:tables[table].append(dict(run=name,**row))
        if 'matrix_fsm' in data:
            fsm=data['matrix_fsm']
            for m in fsm:
                assert sum(m['st'+str(i)] for i in range(16))==m['busy']
                assert m.get('old_c_B',0)==m['acc']*m['c_write_B']
                assert m['acc_wait_st9']==2*m['acc_writes']
            for k in sorted(set(x['k_hw'] for x in fsm)):
                items=[r for r in fsm if r['k_hw']==k]
                fields='eligible cache_hits forwards pf_reads pf_completed pf_overlap pf_wait response_wait arb_wait wb_wait fifo_full busy live drain a_B b_B bias_B old_c_B c_write_B acc_wait_st9 acc_writes'.split()
                add('matrix_summary',k_words=k,n=len(items),max_fifo=max(r['highwater'] for r in items),
                    **{f:sum(r.get(f,0) for r in items) for f in fields})
        if 'api' not in data: continue
        rec=data['descriptor_timeline']
        # Version identity is confined to a single packed A allocation, staged once.
        for op in data['api']:
            if 'gemm' not in op['api']: continue
            idx=op['op_index']
            first=next(x for x in data['stages'] if x['op_index']==idx and x['direction']=='in')
            lo=first['addr']
            hi=lo+first['n']
            seq=[r for r in rec if r['op_index']==idx and r['op']==48]
            assert all(lo<=r['src0']<hi and r['launch']>=first['end'] for r in seq)
            assert not any(d['op_index']==idx and not d['store'] and first['end']<=d['start'] and
                d['spad']<hi and lo<d['spad']+d['bytes'] for d in data['dma'])
            assert not any(r['op_index']==idx and lo<=r['dst']<hi for r in rec)
            versions=Counter((r['src0'],r['m'],r['k_words']) for r in seq)
            add('a_versions',op_index=idx,base=lo,bytes=hi-lo,staged=first['end'],
                descriptors=len(seq),distinct=len(versions),cross_reuses=len(seq)-len(versions),
                within_desc_opportunity=sum(r['n']>16 for r in seq),
                repeated_physical_B=sum(x.get('repeat_a_B',0) for x in data['matrix_fsm'] if x['op_index']==idx))
        for op in sorted(set(r['op'] for r in rec)):
            items=[r for r in rec if r['op']==op]
            bybatch=Counter(r['submit'] for r in items)
            add('opcode_timing',op=op,n=len(items),batches_including_op=len(bybatch),
                **{k:sum(r[v]-r[u] for r in items) for k,u,v in [
                ('submit_publish','submit','publish'),('publish_fetch','publish','fetch'),
                ('fetch_decode','fetch','decode'),('decode_issue','decode','issue'),
                ('issue_launch','issue','launch'),('launch_done','launch','done'),
                ('done_retire','done','retire'),('retire_visible','retire','visible'),
                ('visible_consume','visible','consume')]})
        for group in (0,1):
            items=[d for d in data['dma'] if d['queued']==group]
            if not items: continue
            for store in (0,1):
                sel=[r for r in items if r['store']==store]
                for n,freq in sorted(Counter(d['bytes'] for d in sel).items()):
                    add('dma_sizes',queued=group,store=store,bytes=n,count=freq,
                        busy=sum(d['busy'] for d in sel if d['bytes']==n))
        t=data['axi_transactions']
        for ch in ['ar','aw']:
            items=[r for r in t if r['channel']==ch]
            for k in ['first','last','response']:
                if k not in items[0]: continue
                samples=[r[k]-r['issue' if k!='response' else 'last'] for r in items]
                add('axi_latency',channel=ch,metric=k,n=len(samples),p50=int(np.percentile(samples,50,method='higher')),
                    p95=int(np.percentile(samples,95,method='higher')),max=max(samples))
        # Simulate only a change of host execution cost on repeated LN inputs.
        src=[x for x in data['ln_inputs'] if x['role']!='X' and x['row']]
        assert len(src)==270
        for g in range(9):
            rows=[x for x in data['sfu_rows'] if x['api']=='sfu_layernorm' and x['group']==g]
            assert len(rows)==16
            add('ln_groups',group=g,begin=rows[0]['start'],end=rows[-1]['end'],rows=len(rows),
                busy=sum(d['busy_sfu'] for d in rows),saved_input_bound_B=30*256,
                exposed_bound=sum(x['cycles'] for x in src if x['group']==g))
        assert sum(x['busy'] for x in data['matrix_fsm'])==c['matrix_busy']
        assert sum(x['live'] for x in data['matrix_fsm'])==c['matrix_mac_cycles']
        assert sum(x['cycles'] for x in data['cycle_partition'] if x['view']=='host')==c['total_cycles']
        assert sum(x['cycles'] for x in data['cycle_partition'] if x['view']=='layer')==c['total_cycles']
        assert sum(d['qdma']>0 for d in data['api'])==c['M4']
        for d in data['sfu_rows']:
            if 'softmax' in d['api']:
                assert d['stage_in']==d['stage_out']==d['mmio_in']==d['mmio_out']==64
        add('model_audit',cycle_sum=c['total_cycles'],history_fields=c['history_fields'],
            launch=c['descriptors'],retired=c['uvm_retired'],golden=c['uvm_golden_checks'],qdma=c['qdma'],
            useful=c['sw_useful_macs'],issued=c['sw_issued_macs'],outputs=c['outputs'],layers='4x1024',
            axil_extra=c['uvm_axil']-c['mmio_total'],spad_reads=sum(x['reads'] for x in data['spad_grants']),
            spad_returned=sum(x['responses'] for x in data['spad_grants']),guard='PASS',result='PASS')
    for key,items in tables.items(): write(out,key,items)
if __name__=='__main__':
    out=Path(sys.argv[1])
    detail(out,load(out))
