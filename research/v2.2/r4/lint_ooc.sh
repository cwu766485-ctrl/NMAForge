#!/usr/bin/env bash
set -euo pipefail
export SPYGLASS_HOME=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME
export PATH="$SPYGLASS_HOME/bin:$PATH"
wt="$OUT/worktree"
for mode in 0 1; do
 d="$OUT/lint_$mode"; mkdir "$d"
 cat > "$d/module.prj" <<EOF
set_option top ai_tensor_sfu_core
set_option enableSV yes
set_option define VCS
set_option param ai_tensor_sfu_core.ENABLE_SFU_GELU_RQ=$mode
set_option mthresh 131072
current_methodology "\$SPYGLASS_HOME/GuideWare/2023.12/block/rtl_handoff"
read_file -type verilog $wt/rtl/compute/common/ai_unsigned_divider.v
read_file -type verilog $wt/rtl/compute/common/ai_integer_sqrt.v
read_file -type verilog $wt/rtl/compute/sfu/ai_tensor_sfu_math.v
read_file -type verilog $wt/rtl/memory/ai_sram_1rw.v
read_file -type verilog $OUT/module_src/ai_tensor_sfu_stream.v
read_file -type verilog $OUT/module_src/ai_tensor_sfu_core.v
EOF
 (cd "$d" && spyglass -batch -project module.prj -goal lint/lint_rtl > lint.log 2>&1) || echo "Lint mode $mode rc=$?"
done
