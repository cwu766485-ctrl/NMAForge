"""Matched whole-window and GEMM deltas. Positive time means the target is slower."""
from collections import Counter,defaultdict
from pathlib import Path
import csv,json,sys
from run_r1 import groups

def write(out,name,items):
    with (out/(name+'.csv')).open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(dict.fromkeys(k for row in items for k in row)))
        w.writeheader()
        w.writerows(items)

def load(out):
    return {p.stem:json.loads(p.read_text()) for p in sorted((out/'derived').glob('*.json'))}

def partition(data):
    host=Counter()
    for row in data['host_dut_overlap']:
        h,role,caller=[row[k] for k in ('host','role','caller')]
        if h.startswith('ddr'): k=h
        elif role in ['cmd_slot','guard','payload','kv_canary']: k=role
        elif caller=='poll_dma_done': k='direct_poll'
        elif caller in ('nma_wait','nma_wait_all'): k='completion_wait'
        elif caller=='submit_batch': k='publish'
        elif role=='event': k='event'
        elif role in ['dma_cfg','dma_status','status']: k='direct_setup'
        else: k='other'
        host[k]+=row['cycles']
    assert sum(host.values())==data['cases'][0]['total_cycles']
    return host

def dut_partition(data):
    counts=Counter()
    for d in data['cycle_partition']:
        if d['view']!='dut': continue
        m=d['label']&63
        k={0:'control' if d['label'] else 'idle',1:'Matrix',2:'SFU',16:'KV',32:'DMA',33:'Matrix+DMA'}.get(m,'other')
        counts[k]+=d['cycles']
    assert sum(counts.values())==data['cases'][0]['total_cycles']
    return counts

def compare(out,allruns):
    diffs=[]
    gemms=[]
    phases=[]
    totals=[]
    for run,dat in allruns.items():
        if 'api' not in dat: continue
        for view,bins in [('host',partition(dat)),('dut',dut_partition(dat))]:
            for name,n in bins.items():
                totals.append(dict(run=run,view=view,category=name,cycles=n))
        for op in sorted(set(r['op'] for r in dat['descriptor_timeline'] if r['engine']==4)):
            rows=[r for r in dat['descriptor_timeline'] if r['op']==op]
            counters={k:sum(r.get(k,0) for r in rows) for k in ['busy','draining','sqrt_wait','div_wait','rsp_gap','port_denied']+[f'phase{i}' for i in range(13)]}
            assert counters['busy']==sum(v for k,v in counters.items() if k.startswith('phase'))
            phases.append(dict(run=run,op=op,n=len(rows),**counters))
    def pair(label,i,j,gate='phase10'):
        a,b=(gate+'_case'+str(t) for t in (i,j))
        if a not in allruns or b not in allruns: return
        left,right=allruns[a],allruns[b]
        c,d=left['cases'][0],right['cases'][0]
        assert c['model']==d['model'] and c['budget']==d['budget']
        fields='total_cycles descriptors qdma direct qdma_B direct_B submit_batches doorbells matrix_busy matrix_overlap busy_overlap_mac dma_busy direct_busy qdma_busy dep_wait engine_wait all_idle ctrl_only spad_contention denied_matrix denied_dma a_B b_B old_c_B c_write_B mat_pf_wait spad_highwater mmio_reads mmio_writes mmio actual_delay cpu_wait_cycles ddr_host_ticks validation_ticks cmd_cycles'.split()
        delta={f:d[f]-c[f] for f in fields}
        info=dict(comparison=label,base=a,target=b,model=c['model'])
        hl,hr=partition(left),partition(right)
        h={'host_'+k:hr[k]-hl[k] for k in sorted(set(hl)|set(hr))}
        assert sum(h.values())==delta['total_cycles']
        diffs.append(dict(**info,base_cycles=c['total_cycles'],target_cycles=d['total_cycles'],
            reduction=1-d['total_cycles']/c['total_cycles'],speedup=c['total_cycles']/d['total_cycles'],**delta,**h))
        net=0
        for x,y in zip(left['api'],right['api'],strict=True):
            assert (x['op_index'],x['api'],x['layer'])==(y['op_index'],y['api'],y['layer'])
            if 'gemm' not in x['api']:
                assert x['cycles']==y['cycles']
                continue
            changed={f:y[f]-x[f] for f in 'cycles desc busy_matrix busy_dma idle overlap cmd_slot ddr submit waits direct qdma delay mmio_read mmio_write'.split()}
            net+=changed['cycles']
            gemms.append(dict(**info,op_index=x['op_index'],layer=x['layer'],api=x['api'],
                base_cycles=x['cycles'],target_cycles=y['cycles'],**changed))
        assert net==delta['total_cycles']
    for i in range(6,10):
        pair('Exact_to_K64',100+i,200+i)
        pair('K64_to_K256',200+i,500+i)
        pair('K64_to_RollK64',200+i,400+i)
    for i in [6,7]:
        for p in [100,200,400,500]: pair('M4_minus_M3',p+i,p+i+2)
        pair('24KiB_AUTO_minus_M4',i,i+4,'phase21_budget')
    for name,items in [('paired_deltas',diffs),('paired_gemm',gemms),('sfu_phases',phases),('exclusive',totals)]:
        write(out,name,items)
    if len(allruns)==35: assert len(diffs)==22
if __name__=='__main__':
    out=Path(sys.argv[1])
    compare(out,load(out))
