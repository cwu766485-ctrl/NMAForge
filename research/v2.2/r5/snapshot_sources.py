"""Capture source by actual VCS command/filelist, preserving phase provenance."""
from pathlib import Path
import csv,difflib,hashlib,json,os,re,shutil,subprocess
o=Path(os.environ['OUT']);wt=o/'worktree';b=o/'r4_input'
r4=Path('/home/ray/nmaforge-v2.0/runs/v22_r4_0IdtxLCg/worktree')
cwd=wt/'dv/system/sw_validation/sim'
base=out=o/'compile_snapshots';base.mkdir(exist_ok=True)
def inverse(folder):
    patch=folder/'overlay.diff'
    if not patch.exists():return {}
    result={};lines=patch.read_text().splitlines(True);i=0
    while i<len(lines):
        assert lines[i].startswith('--- ')
        src=Path(lines[i][4:].strip());target=Path(lines[i+1][4:].strip())
        original=target.read_text().splitlines(True);i+=2;hunks=[]
        while i<len(lines) and lines[i].startswith('@@ '):
            m=re.search(r'\+(\d+)(?:,(\d+))?',lines[i])
            start=int(m[1])-1;i+=1;old=[];new=[]
            while i<len(lines) and not lines[i].startswith(('@@ ','--- ')):
                s=lines[i];assert s[0] in ' +-'
                if s[0]!='+':old.append(s[1:])
                if s[0]!='-':new.append(s[1:])
                i+=1
            hunks.append((start,old,new))
        for start,old,new in reversed(hunks):
            assert original[start:start+len(new)]==new,(folder,src,start)
            original[start:start+len(new)]=old
        result[str(src.relative_to(wt))]=''.join(original).encode()
    return result
snapshots={d.name:inverse(d) for d in o.glob('*_probe') if (d/'overlay.diff').exists()}
records=[]
for cmd in sorted(o.glob('*_*/*/compile_command.json')):
    if cmd.parent.name not in ('probe','clean'):continue
    folder=cmd.parent.parent;tag=folder.name;phase=tag.rsplit('_',1)[0]
    if phase=='R5V':continue # failed compile retained separately with its overlay and command.
    params=json.loads(cmd.read_text());fl=Path(params[params.index('-f')+1])
    paths={fl}
    paths.update(Path(v) for v in params if v.endswith('.c'))
    for line in fl.read_text().splitlines():
        s=line.strip()
        if not s or s.startswith(('#','//')):continue
        if s.startswith('+incdir+'):
            inc=(cwd/s[len('+incdir+'):]).resolve()
            paths.update(inc.rglob('*.svh'))
        elif not s.startswith(('+','-')):paths.add((cwd/s).resolve())
    for inc in (wt/'sw/include',wt/'sw/hal/dpi',wt/'dv/system/sw_validation/tests/c'):
        paths.update(inc.glob('*.h'))
    # C overlay paths are compiled verbatim. Non-overlay sources use the
    # precise compile-stage source, not the later research tree.
    prev=snapshots.get(phase+'_probe',{})
    for actual in sorted(paths):
        if not actual.is_file():raise FileNotFoundError(actual)
        if actual.is_relative_to(folder/'overlay'):
            content=actual.read_bytes();name='overlay/'+actual.name;origin='actual probe overlay'
        else:
            rel=str(actual.relative_to(wt));name=rel;origin='phase source'
            if phase in ('H','Hoff'):
                content=(r4/rel).read_bytes()
            elif phase=='R5':
                if rel in prev:content=prev[rel]
                elif (o/'stage'/rel).is_file():content=(o/'stage'/rel).read_bytes()
                elif rel in ('dv/uvm/agent/interfaces/ai_sys_ctrl_if.sv','dv/system/sw_validation/dpi/nma_sw_dpi_pkg.sv','dv/system/sw_validation/env/tb_nma_sw_validation.sv'):
                    content=(r4/rel).read_bytes()
                else:content=actual.read_bytes()
            elif phase=='R5V2':
                if rel in prev:content=prev[rel]
                elif rel=='sw/include/nma_operators.h':content=(o/'stage'/rel).read_bytes()
                else:content=actual.read_bytes()
            elif phase in ('R5V3','R5T'):
                content=prev.get(rel,actual.read_bytes())
            elif phase in ('R5S','R5off') and rel=='dv/system/sw_validation/tests/c/sw_val_phase6_models.c':
                # These clean snapshots were captured before the later
                # monitor-only warm and reset cases were added.
                content=(base/tag/rel).read_bytes()
            else:content=actual.read_bytes()
        dest=base/tag/name;dest.parent.mkdir(parents=True,exist_ok=True);dest.write_bytes(content)
        records.append(dict(build=tag,actual_path=str(actual),snapshot=str(dest.relative_to(o)),sha256=hashlib.sha256(content).hexdigest(),origin=origin))
    shutil.copy2(cmd,base/tag/'compile_command.json')
with (o/'compile_source_hashes.csv').open('w',newline='') as f:
    w=csv.DictWriter(f,fieldnames=list(records[0]));w.writeheader();w.writerows(records)
# Incremental patch against verified restored R4, with research scripts separately.
paths=subprocess.check_output(['git','diff','--name-only'],cwd=wt,text=True).splitlines()
patch=[];manifest=[]
for rel in paths:
    old=(r4/rel).read_bytes();new=(wt/rel).read_bytes()
    if old==new:continue
    patch.extend(difflib.unified_diff(old.decode().splitlines(True),new.decode().splitlines(True),'a/'+rel,'b/'+rel))
    manifest.append((hashlib.sha256(new).hexdigest(),rel))
    dst=o/'final_sources'/rel;dst.parent.mkdir(parents=True,exist_ok=True);dst.write_bytes(new)
(o/'r5_increment.patch').write_text(''.join(patch))
for p in sorted((wt/'research/v2.2/r5').glob('*')):
    if p.is_file():manifest.append((hashlib.sha256(p.read_bytes()).hexdigest(),str(p.relative_to(wt))))
(o/'r5_source.sha256').write_text(''.join(f'{h}  {p}\n' for h,p in manifest))
print('Compile source records',len(records),'R5 incremental files',len(manifest))
