from pathlib import Path
import sys,shutil,difflib
out=Path(sys.argv[1]);base=out/'r3_actual';before=out/'r3a_before'
def diff(a,b,p):return ''.join(difflib.unified_diff(a.splitlines(True),b.splitlines(True),'a/'+str(p),'b/'+str(p)))
restore=[];a=[];c=[]
for f in sorted(base.rglob('*')):
 if not f.is_file():continue
 p=f.relative_to(base);old=before/p
 if old.exists():restore.append(diff(old.read_text(),f.read_text(),p))
 current=p.read_text();aa=current
 if str(p).endswith('sw_val_phase6_models.c'):
    inc=Path('research/v2.2/r4/weight_test.inc').read_text()
    aa=aa.replace('\n'+inc,'',1)
 if str(p).endswith('nma_sw_dpi_bridge.c'):
    aa=aa.replace('''    } else if (strcmp(test_name, "r4_weight") == 0) {
        extern int sw_val_run_r4_weight(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_weight(&dev,seed,case_id);
''','',1)
 a.append(diff(f.read_text(),aa,p));c.append(diff(aa,current,p))
 target=out/'before_b'/p;target.parent.mkdir(parents=True,exist_ok=True);target.write_text(current)
for n,data in [('r3_restore.patch',restore),('r4_a.patch',a),('r4_c.patch',c)]:(out/n).write_text(''.join(data))
