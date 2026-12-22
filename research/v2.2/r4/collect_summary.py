from pathlib import Path
import csv,json,re,sys,math,collections
out=Path(sys.argv[1]);rows=[];checks=[];warm=[];full=[]
def tags(log,name):
    pat=re.compile(r'\['+re.escape(name)+r'\]\s+([^\n]+)')
    return [dict(re.findall(r'([a-zA-Z0-9_]+)=([^\s]+)',m)) for m in pat.findall(log) if '=' in m]
def table(name,rs):
    keys=list(dict.fromkeys(k for x in rs for k in x)) or ['run']
    with (out/name).open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=keys,restval='N/A');w.writeheader();w.writerows(rs)
for f in sorted((out/'runs_r4').glob('*/try*/result.json')):
    m=json.loads(f.read_text());key=m['key'];log=(f.parent/'stdout.log').read_text()
    base=dict(run=key,attempt=f.parent.name,variant=m['variant'],build=m['base'],queue_mode='EXT' if m['external_only'] else 'COMBO',kind=m['build'],
              fuse=m.get('fuse',False),seed=m['seed'],case=m['case'],gate=m['gate'],ok=m['ok'],rc=m['rc'],
              warnings=';'.join(re.findall(r'UVM_WARNING\s*:\s*(\d+)',log)),
              errors=';'.join(re.findall(r'UVM_ERROR\s*:\s*(\d+)',log)),
              fatals=';'.join(re.findall(r'UVM_FATAL\s*:\s*(\d+)',log)),
              path=str(f.parent))
    checks.append(base)
    if not m['ok']:continue
    for x in tags(log,'R4_WEIGHT'):warm.append(dict(run=key,**x))
    for x in tags(log,'R4_WEIGHT_SESSION'):warm.append(dict(run=key,**x))
    for t in ('R4_WEIGHT_MODEL','R4_WEIGHT_MODEL_PREFIX','R4_WEIGHT_MODEL_END','R4_WEIGHT_OWNER'):
        for x in tags(log,t):full.append(dict(run=key,tag=t,**x))
    if m['gate']=='r4_weight_model':
        for x in tags(log,'CLUSTER_TASK_LIFECYCLE'):full.append(dict(run=key,tag='MODEL_LIFECYCLE',**x))
    main=tags(log,'PHASE10_BASELINE')
    if not main:continue
    assert len(main)==1
    r=base|main[0]
    for t in ('PHASE10_RUNTIME','PHASE11_OBS','V21_POLICY','SW_VAL_MATRIX_TELEMETRY','CLUSTER_TASK_LIFECYCLE','SW_VAL_CHECKER_SUMMARY','DMA_PREDICTOR_SUMMARY'):
        x=tags(log,t)
        if x:r.update(x[0])
    assert r['sw_cpu_macs']=='0' and r['golden_skips']=='0' and r['unmatched_completions']=='0' and r['duplicate_descriptors']=='0'
    assert r['err_cpls']=='0' and r['warnings']==r['errors']==r['fatals']=='0'
    assert len(tags(log,'PHASE10_LAYER_PASS'))==4
    r.update(ln_edges=len(tags(log,'R4_LN')),multi_groups=len(tags(log,'R4_FFN_GROUP')),
             multi_fused_groups=len(tags(log,'R4_FFN_GROUP_FUSED')),ffn_single_fused=sum(x.get('effective')=='fused' for x in tags(log,'R4_FFN')))
    ln=tags(log,'R4_LN')
    multi=tags(log,'R4_MULTI')
    heads=tags(log,'R3_HEAD')
    r.update(ln_block_min=min((int(x['block']) for x in ln if 'block' in x),default=0),
        ln_fallbacks=sum(x.get('effective')=='0' for x in ln),
        multi_effective=str(dict(collections.Counter(x.get('effective','?') for x in multi))),
        head_effective=str(dict(collections.Counter(x.get('effective','?') for x in heads))))
    dpath=out/'derived_r4'/f'{key}.json'
    if dpath.exists():
        dd=json.loads(dpath.read_text())['runs'][0]
        for k in ('sfu','matrix','dma','cp','idle','sfu_unclassified','host_DDR','host_command_ddr','pair_count','fused_count','ffn_busy','ffn_gap','static_weight_B','instruction_B','data_dma_B'):
            if k in dd:r[k]=dd[k]
    rows.append(r)
table('all_attempts.csv',checks);table('all_model_runs.csv',rows);table('weight_warm.csv',warm);table('weight_full.csv',full)
expected=[json.loads(x) for x in (out/'expected.jsonl').read_text().splitlines() if x]
# Report unique executed keys, never inflate sample count with retries.
by=collections.defaultdict(list)
for r in checks:by[r['run']].append(r)
def expected_key(spec):
    defaults=[None,None,20261218,'phase10','probe',False,'A',False]
    defaults[:len(spec)]=spec
    v,c,seed,gate,build,ext,base,fuse=defaults
    return f'{base}{"F" if fuse else ""}_{v}_{"EXT" if ext else "COMBO"}_{build}_{gate}_{c}_{seed}'
wanted=set(map(expected_key,expected))
summary=dict(attempts=len(checks),passed_attempts=sum(x['ok'] for x in checks),unique_keys=len(by),
    successful_keys=sum(any(x['ok'] for x in v) for v in by.values()),
    failed_keys=[k for k,v in by.items() if not any(x['ok'] for x in v)],
    expected_entries=len(expected),expected_unique=len(wanted),missing_expected=sorted(wanted-set(by)),unexpected=sorted(set(by)-wanted),full_model_successes=sum(x['gate'] in ('phase10','phase21_budget') and x['ok'] for x in checks))
recovered={}
for c in (0,1):
    first=f'Hoff_0_COMBO_probe_r4_weight_life_{c}_20261218';retry=f'C3_0_COMBO_probe_r4_weight_life_{c}_20261218'
    if first in summary['failed_keys'] and retry in by and any(x['ok'] for x in by[retry]):recovered[first]=retry
summary['weight_model_successes']=sum(x['gate']=='r4_weight_model' and x['ok'] for x in checks)
summary['recovered_failure_links']=recovered
summary['unresolved_failed_keys']=[k for k in summary['failed_keys'] if k not in recovered]
(out/'acceptance.json').write_text(json.dumps(summary,indent=2))
print(json.dumps(summary,indent=2))
