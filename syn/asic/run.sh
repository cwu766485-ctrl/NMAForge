#!/usr/bin/env bash
# NMAForge ASIC synthesis and pre-layout STA.
#   syn/asic/run.sh libs                 convert SRAM Liberty views to .db (once)
#   syn/asic/run.sh elab    [run_name]   elaborate, link, audit
#   syn/asic/run.sh compile [run_name]   full DC run
#   syn/asic/run.sh sta     [run_name]   PrimeTime on that run, all corners
# NMA_TOP=<module> runs one block with the same flow, for example
#   NMA_TOP=ai_tensor_sfu_core NMA_PERIOD_NS=4.0 syn/asic/run.sh compile sfu_4ns
# NMA_PT_DERATE (default 1.0) multiplies late data-path cell delays in PrimeTime;
# use it as a stand-in for the wire delay that pre-layout analysis does not have.
# Defaults are the ASIC product configuration: ai_accel_top, ENABLE_CNM=0,
# ENABLE_MATRIX_B_CACHE=0, 10 ns.
# Library locations come from NMA_PRIVATE_ENV (default syn/private/env.sh), which
# is not in the repository; see syn/asic/README.md.
set -euo pipefail
export NMA_REPO="$(cd "$(dirname "$0")/../.." && pwd)"
source "${NMA_PRIVATE_ENV:-$NMA_REPO/syn/private/env.sh}"
export NMA_STAGE="${1:?stage: libs|elab|compile|sta}"
export NMA_TOP="${NMA_TOP:-ai_accel_top}"
[[ $NMA_TOP == ai_accel_top ]] && export NMA_PARAMS="${NMA_PARAMS-ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0}" || export NMA_PARAMS="${NMA_PARAMS-}"
if [[ $NMA_TOP == ai_accel_top || $NMA_TOP == ai_accel_compute_cluster ]]; then
    export NMA_CLK="${NMA_CLK:-aclk}" NMA_RST="${NMA_RST:-aresetn}"
else
    export NMA_CLK="${NMA_CLK:-clk}" NMA_RST="${NMA_RST:-resetn}"
fi
export NMA_PERIOD_NS="${NMA_PERIOD_NS:-10.0}"
export NMA_DC_CORNER="${NMA_DC_CORNER:-SS125}"
export NMA_PT_DERATE="${NMA_PT_DERATE:-1.0}"
export NMA_CORES="${NMA_CORES:-8}"
export NMA_COMPILE_OPTS="${NMA_COMPILE_OPTS--no_autoungroup}"
export NMA_SDC="${NMA_SDC:-$NMA_REPO/syn/asic/sdc/ai_accel_top.sdc}"
out_root="${NMA_OUT_ROOT:-$NMA_REPO/syn/out}"
run="${2:-${NMA_TOP}_${NMA_PERIOD_NS}ns}"
export NMA_OUT="$out_root/$run" NMA_ALIB="$out_root/alib"
mkdir -p "$NMA_OUT" "$NMA_ALIB"

if [[ $NMA_STAGE == libs ]]; then
    mkdir -p "$NMA_SRAM_DB_DIR"
    cd "$NMA_OUT" && lc_shell -f "$NMA_REPO/syn/asic/scripts/sram_lib2db.tcl" | tee lc.log
    exit
fi
for v in NMA_STD_DB_$NMA_DC_CORNER NMA_SRAM_DB_$NMA_DC_CORNER NMA_SRAM_WRAPPER NMA_SDC; do
    [[ -n ${!v:-} ]] || { echo "BLOCKED_ENV: $v is unset" >&2; exit 127; }
    for f in ${!v}; do [[ -f $f ]] || { echo "BLOCKED_ENV: $v: no file $f" >&2; exit 127; }; done
done
cd "$NMA_OUT"
if [[ $NMA_STAGE == sta ]]; then
    for c in ${NMA_PT_CORNERS:-SS125 SSM40 TT25 FFM40 FF125}; do
        NMA_PT_CORNER=$c pt_shell -f "$NMA_REPO/syn/asic/scripts/pt.tcl" > "pt_$c.log" 2>&1
        grep -h "^NMA_STA" "pt_$c.log" || { echo "STA failed at $c, see $NMA_OUT/pt_$c.log" >&2; exit 1; }
    done
    exit
fi
{
    echo "commit=$(git -C "$NMA_REPO" rev-parse HEAD)"
    echo "rtl_dirty=$(git -C "$NMA_REPO" status --porcelain -- rtl | grep -cE '\.(v|sv|svh)$' || true)"
    echo "rtl_sha256=$(cd "$NMA_REPO" && cat $(sed -n 's#^\.\./\.\./##p' dv/spyglass/a8_rtl.f) syn/asic/rtl/ai_*_asic.v | sha256sum | cut -d' ' -f1)"
    echo "stage=$NMA_STAGE top=$NMA_TOP params=$NMA_PARAMS period_ns=$NMA_PERIOD_NS corner=$NMA_DC_CORNER vt=${NMA_VT:-SVT} compile_opts=$NMA_COMPILE_OPTS"
    echo "tool=$(readlink -f "$(command -v dc_shell)" | grep -oE '[A-Z]-20[0-9.]+(-SP[0-9]+)?' | head -1)"
    echo "started=$(date -u +%FT%TZ)"
} > manifest.txt
set +e
/usr/bin/time -v -o resource.txt dc_shell -f "$NMA_REPO/syn/asic/scripts/dc.tcl" > dc.log 2>&1
rc=$?
set -e
echo "finished=$(date -u +%FT%TZ) exit=$rc" >> manifest.txt
marker=NMA_ELAB_DONE; [[ $NMA_STAGE == compile ]] && marker="NMA_COMPILE_DONE unmapped=0"
if [[ $rc -ne 0 ]] || ! grep -q "^$marker" dc.log; then
    echo "DC $NMA_STAGE failed, see $NMA_OUT/dc.log" >&2; exit 1
fi
cat reports/audit.rpt | head -5
