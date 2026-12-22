from pathlib import Path
import csv,hashlib,os,zipfile,datetime,shutil,json,re
out=Path(os.environ['OUT']);wt=out/'worktree'
zipname=out/'NMAForge_V2.2_R5_Feedback.zip'
assert not zipname.exists(),'Never overwrite a feedback archive'
files={}
def add(p,name=None):
    p=Path(p)
    if p.is_file():
        name=name or str(p.relative_to(out))
        assert name not in files or files[name]==p
        files[name]=p
def tree(root,prefix=''):
    for p in sorted(root.rglob('*')):
        if p.is_file() and not p.is_symlink() and '__pycache__' not in p.parts and p.suffix!='.pyc':
            name=str(Path(prefix)/p.relative_to(root))
            add(p,name)
# Nested R4 artifact keeps the entire verified restore chain.
add(Path('/home/ray/nmaforge-v2.0/runs/v22_r4_0IdtxLCg/NMAForge_V2.2_R4_Feedback.zip'),'R4_Feedback.zip')
add(wt/'research/v2.2/r5/replay.sh','replay.sh')
# Full historical traces used by R5 are needed for independent re-attribution.
# The nested R4 archive contains its original manifests and concise logs.
with (out/'r4_input/raw_manifest.csv').open() as f:
    for record in csv.DictReader(f):
        p=Path(record['path'])
        with p.open('rb') as raw:
            assert hashlib.file_digest(raw,'sha256').hexdigest()==record['sha256']
        assert p.stat().st_size==int(record['bytes'])
        add(p,str(Path('r4_raw')/record['run']/record['attempt']/record['file']))

for p in out.iterdir():
    if p.is_file() and p.suffix in ('.md','.csv','.json','.jsonl','.sha256','.log','.txt','.patch','.py','.sh') and not p.name.startswith('NMAForge_V2.2_R4'):
        add(p)
for p in (out/'worktrees.before',out/'worktrees.after'):add(p)
for p in (out/'compile_snapshots',out/'final_sources',out/'failed_compile_sources',out/'stage'):
    if p.exists():tree(p,p.name)
tree(wt/'research/v2.2/r5','research/v2.2/r5')
# Capture every actual run including unsuccessful attempts. Raw VCS logs and
# passive trace are compacted by ZIP; binaries, coverage, waveforms excluded.
raw=[]
for p in sorted((out/'runs_r5').glob('*/try*/*')):
    if p.is_file() and p.name in ('stdout.log','run.log','command.json','result.json','probe.trace'):
        name=str(p.relative_to(out));add(p,name)
        with p.open('rb') as f:sha=hashlib.file_digest(f,'sha256').hexdigest()
        raw.append(dict(run=p.parent.parent.name,attempt=p.parent.name,file=p.name,path=str(p),bytes=p.stat().st_size,sha256=sha,archive=name))
with (out/'raw_manifest.csv').open('w',newline='') as f:
    w=csv.DictWriter(f,fieldnames=list(raw[0]));w.writeheader();w.writerows(raw)
add(out/'raw_manifest.csv')
for root in sorted(out.glob('*_*')):
    if not root.is_dir():continue
    for p in root.glob('*/compile_command.json'):add(p)
    for p in root.glob('*/compile.log'):add(p)
    if (root/'overlay.diff').exists():add(root/'overlay.diff')
    if root.name.startswith('ppa_') or root.name.startswith('top_ppa_'):
        for p in root.glob('*.rpt'):add(p)
        for p in root.glob('*.log'):
            if p.name in ('dc.log','pt.log','pt_fast.log'):add(p)
        for n in ('registers.txt','constraints.sdc'):add(root/n)
        for p in (root/'reports').glob('*.rpt'):
            if p.name not in ('check_library.rpt',):add(p)
        if (root/'netlist'/'ai_accel_top.sdc').exists():add(root/'netlist'/'ai_accel_top.sdc')
for root in (out/'module_replay',out/'old_equiv',out/'old_act',out/'old_equiv_retry',out/'old_act_retry'):
    if root.exists():
        for p in root.rglob('*'):
            if p.is_file() and p.suffix in ('.log','.txt','.json','.csv','.rpt') and not any(x in ('csrc','simv.daidir','simv.vdb') for x in p.parts):add(p)
for p in (out/'module_vectors').glob('*'):
    if p.is_file() and p.suffix in ('.txt','.sha256','.json'):add(p)
# Independent actual-source replay verification artifacts.
replay=out/'replay_build_verify'
for root in (replay/'R5_probe/probe',replay/'runs_r5'):
    if root.exists():
        for p in root.rglob('*'):
            if p.is_file() and p.name in ('compile.log','compile_stdout.log','compile_command.json','stdout.log','run.log','result.json','command.json','probe.trace') and not any(x in ('csrc','simv_sw_val.daidir') for x in p.parts):
                add(p)
# Archive manifests include self only via ZIP CRC. Record actual retained file hashes.
manifest=[]
sensitive=re.compile(rb'(?:SNPSLMD_LICENSE_FILE|LM_LICENSE_FILE|\b\d{4,5}@[\w.-]+|license server\s*[:=])',re.I)
with zipfile.ZipFile(zipname,'x',compression=zipfile.ZIP_DEFLATED,compresslevel=5,allowZip64=True) as z:
    for name,p in sorted(files.items()):
        with p.open('rb') as f:
            h=hashlib.sha256()
            for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk)
        # Tool-generated logs are checked for explicit credential markers.
        if p.suffix in ('.log','.rpt'):
            with p.open('rb') as f:
                assert not any(sensitive.search(line) for line in f),(name,'license marker')
        z.write(p,name);manifest.append(f'{h.hexdigest()}  {name}\n')
    z.writestr('contents.sha256',''.join(manifest))
with zipfile.ZipFile(zipname) as z:
    assert z.testzip() is None and len(z.namelist())==len(set(z.namelist()))
    for line in z.read('contents.sha256').decode().splitlines():
        h,name=line.split(maxsplit=1)
        with z.open(name) as f:
            digest=hashlib.sha256()
            for chunk in iter(lambda:f.read(1024*1024),b''):digest.update(chunk)
        assert digest.hexdigest()==h,name
with zipname.open('rb') as f:sha=hashlib.file_digest(f,'sha256').hexdigest()
(out/'Feedback.sha256').write_text(f'{sha}  {zipname.name}\n')
print(json.dumps(dict(path=str(zipname),entries=len(files)+1,bytes=zipname.stat().st_size,sha256=sha,raw_files=len(raw))))
