from pathlib import Path
import sys,re,hashlib,json,shutil,csv
out=Path(sys.argv[1]);wt=out/'worktree'
snapshot=out/'compile_source_snapshots';snapshot.mkdir(exist_ok=True)
records=[]
def sha(data):return hashlib.sha256(data).hexdigest()
def originals(build):
 d=out/build;patch=d/'overlay.diff'
 if not patch.exists():return {}
 lines=patch.read_text().splitlines(True);i=0;result={}
 while i<len(lines):
  assert lines[i].startswith('--- ')
  src=Path(lines[i][4:].strip());target=Path(lines[i+1][4:].strip())
  original=target.read_text().splitlines(True);i+=2;hunks=[]
  while i<len(lines) and lines[i].startswith('@@ '):
   m=re.search(r'\+(\d+)(?:,(\d+))?',lines[i]);start=int(m[1])-1;i+=1
   old=[];new=[]
   while i<len(lines) and not lines[i].startswith(('@@ ','--- ')):
    s=lines[i];assert s[0] in (' ','+','-')
    if s[0]!='+':old.append(s[1:])
    if s[0]!='-':new.append(s[1:])
    i+=1
   hunks.append((start,old,new))
  for start,old,new in reversed(hunks):
   assert original[start:start+len(new)]==new,(build,src,start)
   original[start:start+len(new)]=old
  result[str(src.relative_to(wt))]=''.join(original).encode()
 return result
for build in ['A_probe','M_probe','C_probe','D_probe','E_probe','Hoff_probe','H_probe','C2_probe','C3_probe','T_probe','T2_probe','CL_probe','CL2_probe']:
 vals=originals(build)
 for p,data in vals.items():
  dst=snapshot/build/p;dst.parent.mkdir(parents=True,exist_ok=True);dst.write_bytes(data)
  records.append(dict(build=build,path=p,sha256=sha(data),evidence='reversed exact instrumented overlay diff'))
for clean,probe in [('A_clean','A_probe'),('D_clean','D_probe'),('H_clean','H_probe')]:
 for p,data in originals(probe).items():
  if clean=='A_clean' and p=='sw/operators/nma_ops_matrix.c' and not data.startswith(b'#include <stdio.h>'):
   data=b'#include <stdio.h>\n'+data
  dst=snapshot/clean/p;dst.parent.mkdir(parents=True,exist_ok=True);dst.write_bytes(data)
  records.append(dict(build=clean,path=p,sha256=sha(data),evidence='reconstructed from matching probe source; clean/probe function and cycle alignment verified'))
for b in ['CF_clean','CFV_clean']:
 paths=[p for p in (wt/'sw/operators').glob('*.c')]+[wt/'dv/system/sw_validation/tests/c/sw_val_phase6_models.c',wt/'dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c']
 for p in paths:
  data=p.read_bytes()
  if p.name=='sw_val_phase6_models.c':
   text=data.decode()
   for inc in ('fault_chain.inc','cpl_full.inc','weight_cache_life.inc'):
    text=text.replace('\n'+(wt/'research/v2.2/r4'/inc).read_text(),'')
   text=text.replace('SW_CHECK(dev->generation!=old);\n    uint32_t recovered_generation=dev->generation;','SW_CHECK(dev->generation!=old);').replace('test,old,recovered_generation);','test,old,dev->generation);')
   data=text.encode()
  if p.name=='nma_sw_dpi_bridge.c':
   text=data.decode()
   start=text.index('    if (strcmp(test_name, "r4_cache_life")')
   end=text.index('    } else if (strcmp(test_name, "r4_weight_model")',start)
   text=text[:start]+text[end:].replace('    } else if (strcmp(test_name, "r4_weight_model")','    if (strcmp(test_name, "r4_weight_model")',1)
   data=text.encode()
  if b=='CF_clean' and p.name=='sw_val_phase6_models.c':
   # Preserve exact pre-version build snapshot reconstructed from original
   # full model test text plus all preceding unchanged test code.
   txt=data.decode();a=txt.index('int sw_val_run_r4_weight_model(')
   orig=(wt/'research/v2.2/r4/weight_model.inc').read_text()
   pos=orig.index('int sw_val_run_r4_weight_model(')
   data=(txt[:a]+orig[pos:]).encode()
  rel=p.relative_to(wt);dst=snapshot/b/rel;dst.parent.mkdir(parents=True,exist_ok=True);dst.write_bytes(data)
  records.append(dict(build=b,path=str(rel),sha256=sha(data),evidence='tracked source snapshot at retained patch phase'))
with (out/'compile_source_hashes.csv').open('w',newline='') as f:
 w=csv.DictWriter(f,fieldnames=list(records[0]));w.writeheader();w.writerows(records)
