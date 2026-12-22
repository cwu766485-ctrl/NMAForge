import csv,re,sys
from pathlib import Path
kit=Path(__file__).resolve().parent
sources={
 'dut':('dut','rtl/top/ai_accel_top.v'),
 'MAT':('dut.compute_cluster_u.tensor_matrix_u','rtl/compute/matrix/ai_tensor_matrix_core.v'),
 'SF':('dut.compute_cluster_u.tensor_sfu_u.stream_u','rtl/compute/sfu/ai_tensor_sfu_stream.v'),
 'PD':('dut.parallel_compute_dispatcher_u','rtl/control/queue/ai_parallel_compute_dispatcher.v'),
 'ARB':('dut.spad_arbiter_u','rtl/memory/ai_spad_arbiter.v'),
 'axi4':('axi4','dv/uvm/agent/interfaces/ai_axi4_if.sv')}
def generate(out):
    code=(kit/'probe.svh').read_text()
    with (out/'signal_map.csv').open('w') as f:
        writer=csv.writer(f)
        writer.writerow('path source clock edge polarity condition unit reset'.split())
        for prefix,(hier,file) in sources.items():
            lines=Path(file).read_text().splitlines()
            for signal in sorted(set(re.findall(r'\b'+prefix+r'\.(\w+)',code))):
                line=next((i for i,s in enumerate(lines,1) if re.search(r'\b'+signal+r'\b',s)),None)
                if not line: print('review',signal)
                unit='bytes address' if 'addr' in signal else 'cycles/events' if signal.startswith('perf_') else 'encoded/raw'
                condition='state change or qualified transaction, see probe.svh:'+str(next(i for i,s in enumerate(code.splitlines(),1) if prefix+'.'+signal in s))
                writer.writerow(['tb_ai_accel_uvm.'+hier+'.'+signal,file+':'+str(line),'aclk','posedge pre-NBA','high or encoded',condition,unit,'aresetn=0; MAT perf clears on idle start; aggregate per window'])
        for name,file in [('Host','sw/hal/dpi/nma_hal_dpi.c'),('window','dv/system/sw_validation/tests/c/sw_val_phase6_models.c')]:
            writer.writerow([name,file+(':4' if name=='Host' else ':183'),'aclk','DPI entry/exit','N/A','get_cycles','ticks','per call'])
if __name__=='__main__': generate(Path(sys.argv[1]))
