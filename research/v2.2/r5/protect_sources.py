from pathlib import Path
import hashlib,os,subprocess
o=Path(os.environ['OUT']);wt=o/'worktree';r4=Path(os.environ.get('R5_R4_REF','/home/ray/nmaforge-v2.0/runs/v22_r4_0IdtxLCg/worktree'))
protected=['rtl','config','sw/golden','dv/system/sw_validation/checkers','dv/uvm/env/model','dv/uvm/env/scoreboard','dv/uvm/tb/ai_accel_whitebox_bind.sv']
checked=0
for rel in protected:
    ref=r4/rel
    files=[ref] if ref.is_file() else [p for p in ref.rglob('*') if p.is_file()]
    for p in files:
        q=wt/p.relative_to(r4)
        assert q.is_file() and hashlib.sha256(q.read_bytes()).digest()==hashlib.sha256(p.read_bytes()).digest(),p
        checked+=1
for model in ('gpt2','vit'):
    f=f'sw/models/nma_model_tiny_{model}.c'
    marker=f'void nma_model_tiny_{model}_cpu_ref_layers'
    assert (r4/f).read_text().split(marker,1)[1]==(wt/f).read_text().split(marker,1)[1]
tb='dv/system/sw_validation/env/tb_nma_sw_validation.sv'
assert (wt/tb).read_text().split('    assign sys_ctrl.r5_phase[0]',1)[0]==(r4/tb).read_text().rsplit('endmodule',1)[0]
pin='b6b5ec8276981c627ea4b1c92346a111a5e0d245'
assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=wt,text=True).strip()==pin
print('Protected R4 product RTL/default configuration/Golden/scoreboard files:',checked)
print('Both CPU reference model functions and original TB assertion prefix identical.')
print('R5 HEAD equals PIN:',pin)
