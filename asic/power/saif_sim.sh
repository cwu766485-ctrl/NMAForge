#!/usr/bin/env bash
# SAIF for PrimePower from a simulation in the ASIC configuration.
#
#   asic/power/saif_sim.sh <workload> [run_name]
#
# The simulated design is the one DC maps:
#   - RTL from asic/syn/scripts/rtl_list.tcl (ASIC scratchpad and SFU buffers),
#     the private SRAM wrapper and the foundry macro simulation model, so the
#     SAIF has the macro instances of the netlist;
#   - ENABLE_CNM=0, ENABLE_MATRIX_B_CACHE=0, DMA_MAX_BURST_BEATS=32, 512 KiB
#     scratchpad (32768 words per bank);
#   - aclk at ACLK_PERIOD_NS (default 2.5 ns, 400 MHz).
# The scratchpad is the mirrored simulation copy (asic/syn/tb/mirror_scratchpad.py)
# because the testbench checks results through bank0..bank3.
#
# Workloads:
#   qdma   compiled Matrix/SFU/queued-DMA self-test (sw/compiler/qdma_selftest.py);
#          the same program as `real` in asic/syn/tb/run_spad_checks.sh. Flow
#          bring-up only, not a representative workload.
#   compiled   existing format-3 program directory (NMA_COMPILED_DIR), e.g.
#              a compiler-generated decode or DeiT workload that loads via DMA.
#              NMA_COMPILED_AXI_WORDS sets the AXI memory depth in 32-bit words.
#
# Window: NMA_SAIF_START / NMA_SAIF_STOP (aclk cycles after reset release, stop
# exclusive; default the whole run). Run once without them, read the cycle
# counts in sim.log, then rerun with the steady-state window.
#
# Output in $NMA_OUT_ROOT/saif/<run_name> (default asic/out/saif/<workload>):
#   <run_name>.saif, <run_name>.window (SAIF_WINDOW line), sim.log, compile.log.
# Then: NMA_SAIF=<that>.saif NMA_PERIOD_NS=2.5 asic/run.sh power <dc_run>
set -euo pipefail
repo="$(cd "$(dirname "$0")/../.." && pwd)"
source "${NMA_PRIVATE_ENV:-$repo/asic/private/env.sh}"
workload="${1:?workload: qdma|compiled}"
run="${2:-$workload}"
out="$(realpath -m "${NMA_OUT_ROOT:-$repo/asic/out}/saif/$run")"
period="${ACLK_PERIOD_NS:-2.5}"
[[ -n ${NMA_SRAM_WRAPPER:-} && -f $NMA_SRAM_WRAPPER ]] || { echo "BLOCKED_ENV: NMA_SRAM_WRAPPER" >&2; exit 127; }
[[ -n ${NMA_SRAM_VLG// /} ]] || { echo "BLOCKED_ENV: NMA_SRAM_VLG (macro simulation model)" >&2; exit 127; }
axi_words="${NMA_COMPILED_AXI_WORDS:-2097152}"
case $workload in
qdma) program_dir="$out/qdma" ;;
compiled)
    program_dir="$(realpath -e "${NMA_COMPILED_DIR:?NMA_COMPILED_DIR is required for compiled workloads}")"
    for image in program.memh ddr.memh; do
        [[ -s $program_dir/$image ]] || { echo "Missing or empty $image in $program_dir" >&2; exit 2; }
    done
    ;;
*)
    echo "unknown workload $workload" >&2; exit 2 ;;
esac
[[ $axi_words =~ ^[1-9][0-9]*$ ]] || { echo "NMA_COMPILED_AXI_WORDS must be a positive integer" >&2; exit 2; }
[[ ! -e $out ]] || { echo "$out exists; pick another run name" >&2; exit 1; }
mkdir -p "$out"; cd "$out"

# Source list: the DC list with the scratchpad replaced by its mirrored copy.
py="${NMA_PYTHON:-python3}"
rtl_repo="${NMA_RTL_REPO:-$repo}"
"$py" "$repo/asic/syn/tb/mirror_scratchpad.py" "$repo/asic/syn/rtl/ai_scratchpad_asic.v" mirror_scratchpad.v
tclsh "$repo/asic/syn/scripts/rtl_list.tcl" "$rtl_repo" \
    | sed "s#^.*/asic/syn/rtl/ai_scratchpad_asic.v\$#$out/mirror_scratchpad.v#" > rtl.f
grep -q mirror_scratchpad.v rtl.f || { echo "scratchpad not found in the ASIC list" >&2; exit 1; }
echo "$NMA_SRAM_WRAPPER" >> rtl.f
for f in $NMA_SRAM_VLG; do echo "$f" >> rtl.f; done

sim="$repo/dv/subsystem/top_smoke"
dut=tb_ai_accel_smoke.dut
vcs_args=(vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all +memcbk +define+VCS
    +define+UNIT_DELAY +define+no_warning +define+NO_INPUT_FLOATING_CHECK
    +define+AI_NO_CNM +define+AI_SPAD_WORDS_PER_BANK=32768
    -pvalue+$dut.ENABLE_CNM=0 -pvalue+$dut.ENABLE_MATRIX_B_CACHE=0 -pvalue+$dut.DMA_MAX_BURST_BEATS=32
    "+incdir+$out" "+incdir+$repo/dv/block/control/agent" "+incdir+$repo/dv/block/dma/agent"
    "+incdir+$sim/fixtures" -top tb_ai_accel_smoke)
# The testbench includes the mapper fixture; generate it here, not in the source tree.
"$py" "$repo/sw/tools/cimforge_mapper.py" --svh "$out/ai_transformer_workload.svh" \
    --manifest "$out/transformer_manifest.json" \
    --decode-mapping-policy gemm --spad-bytes $((16*32768)) > mapper.log
window=()
[[ -n ${NMA_SAIF_START:-} ]] && window+=("+SAIF_START_CYCLE=$NMA_SAIF_START")
[[ -n ${NMA_SAIF_STOP:-} ]] && window+=("+SAIF_STOP_CYCLE=$NMA_SAIF_STOP")

if [[ $workload == qdma ]]; then
    "$py" "$repo/sw/compiler/qdma_selftest.py" --out "$program_dir" > qdma_gen.log 2>&1
fi
# Keep the plusarg short because the testbench uses fixed-width file paths.
ln -s "$program_dir" program
"${vcs_args[@]}" +define+AI_COMPILED_PROGRAM +define+AI_REPRESENTATIVE_LONG_TASK \
    "+define+AI_COMPILED_AXI_WORDS=$axi_words" -f rtl.f "$sim/env/ai_accel_sva.sv" \
    "$repo/dv/block/dma/env/axi_memory_model.sv" "$sim/tb/tb_ai_accel_smoke.sv" \
    -Mdir=csrc -o simv > compile.log 2>&1 || { echo "compile failed, see $out/compile.log" >&2; exit 1; }
./simv +ntb_random_seed=1 +AI_RANDOM_CASES=0 +AI_SEED=1 "+ACLK_PERIOD_NS=$period" \
    +AI_COMPILED_PROGRAM +AI_COMPILED_DIR=program "+SAIF_FILE=$out/$run.saif" "${window[@]}" \
    > sim.log 2>&1 || { echo "simulation failed, see $out/sim.log" >&2; exit 1; }

pass='^COMPILED_PROGRAM_PASS'
grep -q "$pass" sim.log || { echo "workload did not pass, see $out/sim.log" >&2; exit 1; }
grep -h '^SAIF_WINDOW' sim.log > "$run.window" || { echo "no SAIF_WINDOW line, see $out/sim.log" >&2; exit 1; }
[[ -s $run.saif ]] || { echo "no SAIF written" >&2; exit 1; }
grep -h "$pass" sim.log | cut -c1-200
cat "$run.window"
echo "SAIF_SIM_DONE workload=$workload saif=$out/$run.saif period_ns=$period"
