#!/usr/bin/env bash
# Checks asic/syn/rtl/ai_scratchpad_asic.v against rtl/memory/ai_scratchpad.v.
#   unit    random traffic, reference and ASIC side by side, parity injection
#   shadow  real-top smoke (CNM on) with the ASIC memory compared on every read
#   real    ENABLE_CNM=0 top with the ASIC memory as its only storage, running the
#           compiled Matrix/SFU/queued-DMA self-test against its golden data
# With NMA_PRIVATE_ENV set (or asic/private/env.sh present) `real` also runs on
# the foundry Verilog macro model. Output goes to asic/out/spad_checks.
set -euo pipefail
repo="$(cd "$(dirname "$0")/../../.." && pwd)"
out="${NMA_OUT_ROOT:-$repo/asic/out}/spad_checks"; rm -rf "$out"; mkdir -p "$out"; cd "$out"
sim="$repo/dv/subsystem/top_smoke/sim"
vcs_base=(vcs -full64 -sverilog -timescale=1ns/1ps -debug_access+all +define+VCS)
asic="$repo/asic/syn/rtl/ai_scratchpad_asic.v"
model="$repo/asic/syn/rtl/ai_spad_sram_4096x32_model.v"
shadow="$repo/asic/syn/tb/ai_spad_asic_shadow.sv"

"${vcs_base[@]}" +define+AI_SPAD_ASIC_MODULE=ai_scratchpad_asic "$repo/rtl/memory/ai_scratchpad.v" \
    "$asic" "$model" "$shadow" "$repo/asic/syn/tb/tb_spad_asic.sv" -top tb_spad_asic \
    -Mdir=csrc_unit -o simv_unit > unit_comp.log 2>&1
for seed in 1 2 3; do
    ./simv_unit +ntb_random_seed=$seed > unit_$seed.log 2>&1
    grep -h "^SPAD_ASIC_UNIT_PASS" unit_$seed.log; grep -h "^SPAD_ASIC_SHADOW_PASS" unit_$seed.log
done

# The mapper fixture is generated here, not in the source tree.
python3 "$repo/sw/tools/cimforge_mapper.py" --svh "$out/ai_transformer_workload.svh" \
    --decode-mapping-policy gemm --spad-bytes $((16*32768)) > mapper.log
# Make the simulation source list independent of the working directory.
awk -v d="$sim" '/^[.][.]?\// {print d "/" $0; next} {print}' "$sim/ai_accel.f" > top.f
top_args=(+define+AI_SPAD_WORDS_PER_BANK=32768 "+incdir+$out" "+incdir+$repo/dv/block/control/agent"
    "+incdir+$repo/dv/block/dma/agent" "+incdir+$repo/dv/subsystem/top_smoke/fixtures"
    -top tb_ai_accel_smoke)
tb=("$repo/dv/block/dma/env/axi_memory_model.sv" "$repo/dv/subsystem/top_smoke/tb/tb_ai_accel_smoke.sv")
"${vcs_base[@]}" "${top_args[@]}" +define+AI_SPAD_ASIC_MODULE=ai_scratchpad_asic -f top.f "${tb[@]}" \
    "$asic" "$model" "$shadow" -Mdir=csrc_shadow -o simv_shadow > shadow_comp.log 2>&1
./simv_shadow +ntb_random_seed=12345 +AI_RANDOM_CASES=20 +AI_SEED=12345 > shadow.log 2>&1
grep -h "^TEST PASS" shadow.log; grep -h "^SPAD_ASIC_SHADOW_PASS" shadow.log

# `real`: the testbench reads the storage through bank0..bank3, so a simulation
# copy of the wrapper mirrors its writes into arrays of that name.
python3 - "$asic" real_scratchpad.v <<'PY'
import sys
s = open(sys.argv[1]).read()
m = "\n".join(f"    reg [31:0] bank{b} [0:WORDS_PER_BANK-1];\n    always @(posedge clk) if (g_bank[{b}].enable && g_bank[{b}].write)\n"
              f"        bank{b}[g_bank[{b}].row] <= (bank{b}[g_bank[{b}].row] & ~g_bank[{b}].wmask) | (g_bank[{b}].wdata & g_bank[{b}].wmask);"
              for b in range(4))
m += "\n    reg bank0_parity [0:WORDS_PER_BANK-1];\n"
i = s.rindex("endmodule")
open(sys.argv[2], "w").write(s[:i] + m + s[i:])
PY
sed "s#^.*/rtl/memory/ai_scratchpad.v#$out/real_scratchpad.v#" top.f > real.f
python3 "$repo/sw/compiler/qdma_selftest.py" --out "$out/qdma" > qdma_gen.log 2>&1
real() {  # name, SRAM sources and defines
    local n=$1; shift
    "${vcs_base[@]}" "${top_args[@]}" +define+AI_COMPILED_PROGRAM +define+AI_REPRESENTATIVE_LONG_TASK \
        +define+AI_NO_CNM -pvalue+tb_ai_accel_smoke.dut.ENABLE_CNM=0 +define+AI_COMPILED_AXI_WORDS=2097152 \
        -f real.f "${tb[@]}" "$@" -Mdir=csrc_$n -o simv_$n > $n.comp.log 2>&1
    ./simv_$n +ntb_random_seed=1 +AI_RANDOM_CASES=0 +AI_SEED=1 +ACLK_PERIOD_NS=10.0 \
        +AI_COMPILED_PROGRAM "+AI_COMPILED_DIR=$out/qdma" > $n.log 2>&1
    echo -n "$n: "; grep -h "^COMPILED_PROGRAM_PASS" $n.log
}
real real_model "$model"
env_file="${NMA_PRIVATE_ENV:-$repo/asic/private/env.sh}"
if [[ -f $env_file ]]; then
    source "$env_file"
    sed -i '/rtl\/memory\/ai_sram_1rw.v/d' real.f
    real real_macro "$NMA_SRAM_WRAPPER" $NMA_SRAM_VLG "$repo/asic/syn/rtl/ai_sram_1rw_asic.v" +define+UNIT_DELAY +define+no_warning +define+NO_INPUT_FLOATING_CHECK
else
    echo "real_macro: SKIPPED (no private library environment)"
fi
echo "SPAD_ASIC_CHECKS_PASS"
