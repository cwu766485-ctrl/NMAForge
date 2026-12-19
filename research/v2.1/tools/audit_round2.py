#!/usr/bin/env python3
"""Read a Round 2 run root. Write a new audit directory, even for incomplete runs.
The source UVM runner and collector remain authoritative. Stdlib only."""
import argparse, csv, hashlib, json, re
from pathlib import Path

PIN='797b0efa6f57afaf4895e69c1cd990b69d0c669e'
HASH={
 'base':'f30c2bb20e621157436632c6cd150b5d4b412f5315b2ae79c18139b276810a13',
 'exact':'5bbdbd7785e0609ff7ea59ae7cf300d4642b1ffeb97598805706c98944b09af2',
 'k64':'c63bc73d02e99ceefb5b872e9db15f57beffce2284eb800d0f9378a92cc3eb61',
 'roll':'902087578537ea3f03e242439b3492972ab6afc54cc517646d222fd041f2ac3e'}
IDS=(6,7,8,9)
MODES={6:('M3','TinyGPT2'),7:('M3','TinyViT'),8:('M4','TinyGPT2'),9:('M4','TinyViT')}
SEED=20261218
def check(ok,what):
    if not ok: raise ValueError(what)
def readj(p):return json.loads(p.read_text())
def readc(p):
    with p.open(encoding='utf-8-sig',newline='') as f:return list(csv.DictReader(f))
def write(p,rows,head):
    cols=list(dict.fromkeys(head+[k for r in rows for k in r]))
    with p.open('x',newline='',encoding='utf-8') as f:
        w=csv.DictWriter(f,fieldnames=cols);w.writeheader();w.writerows(rows)
def tags(s,t):
    return [dict(re.findall(r'(\w+)=([^\s]+)',a)) for a in re.findall(r'\['+t+r'\]\s+([^\n]*)',s)]
def arm_info(root,a):
    d=root/a;v=d/'vcs';meta=readj(d/'run.json')
    check(meta['sha']==PIN and meta['variant']==a,'pin or variant')
    check(meta['cases']==[f'phase10:{i}:{SEED}' for i in IDS],'run.json cases')
    m=d/'snapshot/sw/operators/nma_ops_matrix.c'
    check(meta['matrix_sha256']==HASH[a]==hashlib.sha256(m.read_bytes()).hexdigest(),'matrix source hash')
    cmd=readj(v/'compile_command.json')
    check(str(m) in cmd and all('+define+AI_'+x in cmd for x in
          ('SPAD_WORDS_PER_BANK=32768','ENABLE_CNM=0','ENABLE_MATRIX_B_CACHE=0','DMA_MAX_BURST_BEATS=32','REPRESENTATIVE_LONG_TASK')),'compile path or flags')
    check(sorted(readj(v/'cases.json'))==[['phase10',i,SEED] for i in IDS],'cases.json')
    results=readj(v/'results.json')
    check(sorted((z[0],z[1]) for z in results)==[('phase10',i) for i in IDS],'missing, extra or duplicate results')
    flags={z[1]:z[2] for z in results}
    rc=(root/(a+'.rc')).read_text().strip() if (root/(a+'.rc')).exists() else 'missing'
    return flags,meta['domain'],rc
def case_info(root,a,i,flags,domain,rc):
    d=root/a;v=d/'vcs';mode,model=MODES[i]
    check(flags[i] is True,'VCS runner reported failure')
    p=v/f'phase10_case{i}'
    s=(p/'stdout.log').read_text(errors='replace')
    log=(p/'run.log').read_text(errors='replace') if (p/'run.log').exists() else ''
    combined=s+'\n'+log
    check('[SW_VAL_PASS]' in combined and '** Report counts by severity' in combined,'missing validation or UVM summary')
    for kind in ['WARNING','ERROR','FATAL']:
        values=re.findall(r'UVM_'+kind+r'\s*:\s*(\d+)',combined)
        check(values and not any(map(int,values)),kind+' missing or nonzero')
    b=tags(s,'PHASE10_BASELINE');raw=tags(s,'PHASE10_LAYER_PASS')
    check(len(b)==1 and len(raw)==4,'expected 1 baseline and 4 layers on stdout')
    for k,val in dict(model=model,mode=mode[1:],seed=SEED,guarded=1,threshold=256).items():
        check(b[0][k]==str(val),'stdout '+k)
    check(sorted(int(z['layer']) for z in raw)==[1,2,3,4] and
          all(int(z['elements'])==1024 and int(z['model'])==i%2 for z in raw),'stdout layer identity or size')
    def match(z):return z['mode']==mode and z['model']==model
    metrics=readc(d/'tables/V1_11_RUNTIME_ABLATION.csv')
    rows=[r for r in metrics if match(r)]
    check(len(rows)==1 and len(metrics)==4,'metrics row count')
    r=rows[0]
    for k,val in dict(measurement_domain='RTL Simulation',status='PASS',profile='asic_product',
                      seed=SEED,guarded=1,threshold=256,outputs=16 if i%2 else 4096,
                      sw_useful_macs=3343360 if i%2 else 3538944,sw_issued_macs=3346432 if i%2 else 3538944).items():
        check(r[k]==str(val),'metric '+k)
    for k in ('total_cycles','spad_highwater','sw_issued_macs','outputs','dma_read_bytes','dma_write_bytes','matrix_mac_cycles'):
        check(b[0][k]==r[k],'stdout/CSV '+k)
    for fields in ['total_cycles observed_cycles','descriptors completions uvm_retired','sw_issued_macs uvm_retired_shape_macs',
                   'dma_read_bytes axi_dma_read_bus','dma_write_bytes axi_dma_write_valid','uvm_matrix_launches uvm_matrix_retired']:
        check(len({int(r[x]) for x in fields.split()})==1,fields)
    for field in ['sw_cpu_macs','uvm_unmatched_completions','uvm_err_cpls','uvm_golden_skips']+[x for x in r if x.startswith('uvm_dma_') and x.endswith('_errors')]:
        check(int(r[field])==0,field)
    for field in ['total_cycles','descriptors','matrix_mac_cycles','uvm_golden_checks','uvm_dma_load_data_checks','uvm_dma_store_data_checks']:
        check(int(r[field])>0,field)
    check(mode!='M4' or int(r['matrix_overlap'])>0,'M4 lacks overlap')
    layers=[z for z in readc(d/'tables/V1_11_LAYER_PERFORMANCE.csv') if match(z)]
    check(sorted(int(z['layer']) for z in layers)==[1,2,3,4],'layer CSV keys')
    for z in layers:
        check(all(z[k]==r[k] for k in ('measurement_domain','profile','seed','guarded','threshold','status')),'layer metadata')
        check(int(z['elements'])==1024 and any(t['layer']==z['layer'] and t['cycles']==z['cycles'] for t in raw),'layer counts or cycles')
    check(domain=='RTL_REVIEW_REQUIRED' and rc=='0','incomplete arm or nonzero exit; inspect all logs')
    return r,layers

def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('run',type=Path);p.add_argument('out',type=Path)
    p.add_argument('--only',choices=HASH);args=p.parse_args();root=args.run.resolve();out=args.out.resolve()
    out.mkdir(parents=True,exist_ok=False);rows=[];layers=[];index={};pairs=[]
    arms=[args.only] if args.only else list(HASH)
    for a in arms:
        d=root/a
        try: info=arm_info(root,a);why=''
        except Exception as e: why=str(e)
        for i in IDS:
            mode,model=MODES[i]
            common=dict(variant=a,case_id=i,mode=mode,model=model)
            row=dict(**common,audit='INCOMPLETE',issue=why)
            if why:
                if not d.exists():row.update(audit='NOT_RUN')
                elif (d/'run.json').is_file():
                    try:
                        if readj(d/'run.json')['domain']=='NOT_RUN':row.update(audit='NOT_RUN')
                    except (KeyError,ValueError):pass
            else:
                try:
                    r,ll=case_info(root,a,i,*info)
                    row.update(r);row.update(audit='CHECKED',arena_peak_B=int(r['spad_highwater'])-9280)
                    for z in ll: layers.append({**z,**common})
                    index[a,i]=row
                except Exception as e:row.update(audit='FAIL' if info[0][i] is False else 'REVIEW',issue=str(e))
            rows.append(row)
    for u,v in [('base','exact'),('exact','k64'),('exact','roll'),('base','k64'),('base','roll')]:
        if u not in arms or v not in arms:continue
        for i in IDS:
            x,y=index.get((u,i)),index.get((v,i))
            rec=dict(reference=u,candidate=v,case_id=i,mode=MODES[i][0],model=MODES[i][1],comparison='UNAVAILABLE')
            if x and y:
                t=int(x['total_cycles']);z=int(y['total_cycles'])
                rec.update(comparison='PAIRED',ref_cycles=t,candidate_cycles=z,
                           cycle_reduction_pct=round(100*(1-z/t),5),speedup=round(t/z,6),
                           arena_reduction_pct=round(100*(1-y['arena_peak_B']/x['arena_peak_B']),5))
                for key in ('total_cycles','descriptors','uvm_matrix_launches','matrix_busy','matrix_mac_cycles','dma_read_bytes',
                            'dma_write_bytes','spad_highwater','matrix_overlap','mmio_total','cpu_wait_cycles','ddr_host_ticks','spad_contention'):
                    if x.get(key) and y.get(key):rec['delta_'+key]=int(y[key])-int(x[key])
            pairs.append(rec)
    write(out/'cases.csv',rows,['variant','case_id','mode','model','audit','issue'])
    write(out/'layers.csv',layers,['variant','case_id','mode','model','layer','cycles'])
    write(out/'pairs.csv',pairs,['reference','candidate','case_id','mode','model','comparison'])
    print(f'Checked {len(index)}/{len(rows)} cases, {len(layers)} layers. Review anomalies before making any claims.')
    for r in rows:
        if r['audit']!='CHECKED':print(r['variant'],r['case_id'],r['audit'],r['issue'])
    return int(len(index)!=len(rows))
if __name__=='__main__':raise SystemExit(main())
