from pathlib import Path
import hashlib,zipfile,csv,sys,json,re,shutil,subprocess
out=Path(sys.argv[1]);wt=out/'worktree'
bundle=out/'feedback_payload'
if bundle.exists():raise SystemExit('payload exists; preserve and choose another output directory')
bundle.mkdir()
def digest(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1<<20),b''):h.update(b)
 return h.hexdigest()
def put(src,rel=None):
 dst=bundle/(rel or src.name);dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst)
def safe_text(src,dst,compact=False):
 dst.parent.mkdir(parents=True,exist_ok=True)
 sensitive=re.compile(r'LM_LICENSE_FILE|SNPSLMD_LICENSE_FILE|license server\s*[:=]|\b\d{4,5}@[\w.-]+',re.I)
 with src.open(errors='replace') as f,dst.open('w') as g:
  for line in f:
   if sensitive.search(line):continue
   if compact and (line.startswith('R1 ') or not (re.search(r'\[(?:PHASE|R[234]_|V21_|SW_VAL_|CLUSTER_|DMA_PREDICTOR|SW_DPI|UVM_ERROR|UVM_FATAL)',line) or re.search(r'^(?:UVM_|SW_VAL_|CPU Time:|Sun |Fatal:|Error-)',line))):continue
   g.write(line)
# Research chain and all changed source snapshots.
r3=Path('/home/ray/nmaforge-v2.0/runs/v22_r3_8dnci831/NMAForge_V2.2_R3_Feedback.zip')
assert digest(r3)=='46849966f5b45e99e8ba100a7db2875b1a21ccee3d6eff092dd53eff9085d18e'
put(r3,'R3_Feedback.zip')
for p in out.glob('*.patch'):put(p)
for n in ('check_r3.py','source.sha256','replay.sh','REPRODUCE.md','REPORT_CN.md','RTL_DECISION.md','SFU_FUSION_SPEC.md','expected.jsonl','trees','mutation_checks.log','environment.txt','module_vectors.sha256'):
 p=out/n
 if p.exists():put(p)
for p in sorted(out.glob('*.csv')):put(p)
for p in sorted(out.glob('*.json')):
 if p.name.startswith(('winner','gate','acceptance','weight_attribution','history_final')):put(p)
for p in sorted((wt/'research/v2.2/r4').glob('*')):
 if p.is_file() and p.suffix!='.pyc':put(p,'research/v2.2/r4/'+p.name)
put(Path('/home/ray/workspace/NMAForge/docs/design/NMAForge_V2.2_R4_Codex.md'),'NMAForge_V2.2_R4_Codex.md')
for p in (out/'module_src').glob('*.v'):put(p,'module_src/'+p.name)
for name in subprocess.check_output(['git','-C',str(wt),'diff','--name-only'],text=True).splitlines():put(wt/name,'final_sources/'+name)
# Builds: commands, exact instrumentation overlays, and source hash files.
for p in out.iterdir():
 if not p.is_dir():continue
 for q in p.glob('*/compile_command.json'):
  put(q,f'build_commands/{p.name}/{q.parent.name}/compile_command.json')
 for folder in ('overlay','sources'):
  q=p/folder
  if q.is_dir():
   for f in q.iterdir():
    if f.is_file() and f.suffix in ('.c','.h','.sv','.f'):put(f,f'build_sources/{p.name}/{folder}/{f.name}')
 if (p/'overlay.diff').exists():put(p/'overlay.diff',f'build_sources/{p.name}/overlay.diff')
for p in (out/'build_manifest').glob('*.sha256'):put(p,'build_manifest/'+p.name)
for p in (out/'compile_source_snapshots').rglob('*'):
 if p.is_file():put(p,'compile_source_snapshots/'+str(p.relative_to(out/'compile_source_snapshots')))
# Small machine-readable per-attempt evidence; full raw files remain local.
manifest=[]
for f in sorted((out/'runs_r4').glob('*/try*/result.json')):
 m=json.loads(f.read_text());rel=Path('attempts')/f.parent.parent.name/f.parent.name
 for q in f.parent.glob('*'):
  if q.is_file() and q.name in ('stdout.log','run.log','probe.trace','result.json','command.json'):
   manifest.append(dict(run=m['key'],attempt=f.parent.name,file=q.name,path=str(q),bytes=q.stat().st_size,sha256=digest(q)))
 for name in ('command.json','result.json'):
  if (f.parent/name).exists():put(f.parent/name,str(rel/name))
 q=f.parent/'stdout.log'
 if q.exists():safe_text(q,bundle/rel/'stdout.log',compact=m['ok'])
 if not m['ok'] and (f.parent/'probe.trace').exists():put(f.parent/'probe.trace',str(rel/'probe.trace'))
with (bundle/'raw_manifest.csv').open('w',newline='') as f:
 w=csv.DictWriter(f,fieldnames=list(manifest[0]));w.writeheader();w.writerows(manifest)
# Build failures, module tests, legacy regressions, local OOC reports.
for p in sorted(out.glob('*.log')):
 safe_text(p,bundle/'logs'/p.name)
for folder in ['module_test','module_test2','module_test3','module_fault','module_fault2','module_fault3','module_lut','module_final','module_off','module_prot','old_equiv','old_act','lint_0','lint_1','ppa_0','ppa_1']:
 p=out/folder
 if not p.is_dir():continue
 for q in p.glob('*'):
  if q.is_file() and q.suffix in ('.log','.stdout','.rpt','.txt','.prj','.sdc'):
   if q.name not in ('vectors.txt','mutated_vectors.txt','filenames.log','command.log') and not q.name.startswith(('vectors_','v_')):
    safe_text(q,bundle/'evidence'/folder/q.name)
 if folder.startswith('lint_'):
  for q in p.glob('module/consolidated_reports/*/moresimple.rpt'):safe_text(q,bundle/'evidence'/folder/'moresimple.rpt')
# Top seeded smoke raw check summary, not generated fixture or binary.
q=out/'replay_a/dv/subsystem/top_smoke/sim/ai_accel_smoke.log'
if q.exists():safe_text(q,bundle/'evidence/top_smoke/ai_accel_smoke.log')
# Hash source and data inventory, then verify actual archive entries and CRC.
files=sorted(p for p in bundle.rglob('*') if p.is_file())
with (bundle/'contents.sha256').open('w') as f:
 for p in files:f.write(digest(p)+'  '+str(p.relative_to(bundle))+'\n')
zip_path=out/'NMAForge_V2.2_R4_Feedback.zip'
if zip_path.exists():raise SystemExit('existing feedback ZIP preserved')
with zipfile.ZipFile(zip_path,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=6) as z:
 for p in sorted(bundle.rglob('*')):
  if p.is_file():z.write(p,str(p.relative_to(bundle)))
with zipfile.ZipFile(zip_path) as z:
 names=z.namelist();assert len(set(names))==len(names) and z.testzip() is None
 expected={}
 for line in z.read('contents.sha256').decode().splitlines():
  h,p=line.split(maxsplit=1);expected[p]=h
 assert set(expected)==set(names)-{'contents.sha256'}
 for p,h in expected.items():assert hashlib.sha256(z.read(p)).hexdigest()==h,p
print(f'{len(names)} entries checked')
print(digest(zip_path),zip_path)
