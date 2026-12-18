#!/usr/bin/env bash
# NMAForge ASIC synthesis and pre-layout STA.
#   asic/run.sh libs                 convert SRAM Liberty views to .db (once)
#   asic/run.sh elab    [run_name]   elaborate, link, audit
#   asic/run.sh compile [run_name]   full DC run
#   asic/run.sh sta       [run_name]   PrimeTime on that run, all corners
#   asic/run.sh sta_audit [run_name]   PrimeTime ICG coverage/test-enable audit
#   asic/run.sh lec       [run_name]   Formality, RTL against that run's netlist (SVF)
#   asic/run.sh lec_hier  [run_name]   Formality hierarchical/blackbox/subdesign LEC
#   asic/run.sh power     [run_name]   PrimePower with NMA_SAIF=<file.saif> (TT25 by default)
#   asic/run.sh gls       [run_name]   Gate-level simulation (functional or NMA_GLS_SDF)
# NMA_TOP=<module> runs one block with the same flow, for example
#   NMA_TOP=ai_tensor_sfu_core NMA_PERIOD_NS=4.0 asic/run.sh compile sfu_4ns
# NMA_PT_DERATE (default 1.0) multiplies late data-path cell delays in PrimeTime;
# use it as a stand-in for the wire delay that pre-layout analysis does not have.
# power: NMA_SAIF (required), NMA_WORKLOAD (default: SAIF file name),
# NMA_SAIF_STRIP (default tb_ai_accel_smoke/dut), NMA_POWER_CORNERS (default TT25);
# the window length is read from <saif without .saif>.window if present.
# NMA_PERIOD_NS must be the period of the analysis (2.5 for 400 MHz) for sta and power.
# Defaults are the ASIC product configuration: ai_accel_top, ENABLE_CNM=0,
# ENABLE_MATRIX_B_CACHE=0, 10 ns.
# Library locations come from NMA_PRIVATE_ENV (default asic/private/env.sh), which
# is not in the repository; see asic/README.md.
set -euo pipefail
export NMA_REPO="$(cd "$(dirname "$0")/.." && pwd)"
source "${NMA_PRIVATE_ENV:-$NMA_REPO/asic/private/env.sh}"
export NMA_STAGE="${1:?stage: libs|elab|compile|sta|sta_audit|lec|lec_hier|power|gls}"
export NMA_TOP="${NMA_TOP:-ai_accel_top}"
export NMA_PROFILE="${NMA_PROFILE:-asic_product}"
if [[ $NMA_TOP == ai_accel_top ]]; then
    if [[ -z ${NMA_PARAMS+x} ]]; then
        eval "$(python3 "$NMA_REPO/config/scripts/generate_build_config.py" --profile "$NMA_PROFILE" --out-dir "/tmp/nma_cfg_$$" --print-env | grep -E '^(NMA_PARAMS)=')"
        rm -rf "/tmp/nma_cfg_$$"
    fi
else
    export NMA_PARAMS="${NMA_PARAMS-}"
fi
if [[ $NMA_TOP == ai_accel_top || $NMA_TOP == ai_accel_compute_cluster ]]; then
    export NMA_CLK="${NMA_CLK:-aclk}" NMA_RST="${NMA_RST:-aresetn}"
else
    export NMA_CLK="${NMA_CLK:-clk}" NMA_RST="${NMA_RST:-resetn}"
fi
export NMA_PERIOD_NS="${NMA_PERIOD_NS:-10.0}"
[[ -n ${NMA_DC_CORNER:-} ]] && NMA_DC_CORNER_SET=1; [[ -n ${NMA_VT:-} ]] && NMA_VT_SET=1
export NMA_DC_CORNER="${NMA_DC_CORNER:-SS125}"
export NMA_PT_DERATE="${NMA_PT_DERATE:-1.0}"
export NMA_CORES="${NMA_CORES:-8}"
export NMA_COMPILE_OPTS="${NMA_COMPILE_OPTS--no_autoungroup}"
# Low power: NMA_CLOCK_GATING=1 adds DC clock gating (compile_ultra -gate_clock);
# NMA_CG_MIN_BITS / NMA_CG_MAX_FANOUT size the gated groups.
export NMA_CLOCK_GATING="${NMA_CLOCK_GATING:-0}" NMA_CG_MIN_BITS="${NMA_CG_MIN_BITS:-4}" NMA_CG_MAX_FANOUT="${NMA_CG_MAX_FANOUT:-64}"
export NMA_SDC="${NMA_SDC:-$NMA_REPO/asic/syn/sdc/ai_accel_top.sdc}"
out_root="${NMA_OUT_ROOT:-$NMA_REPO/asic/out}"
run="${2:-${NMA_TOP}_${NMA_PERIOD_NS}ns}"
export NMA_OUT="$out_root/$run" NMA_ALIB="$out_root/alib"
mkdir -p "$NMA_OUT" "$NMA_ALIB"
# lec, lec_hier, sta_audit, power and gls analyse an existing netlist: take its
# Vt set and DC corner from the run's manifest unless set explicitly.
if [[ $NMA_STAGE == lec || $NMA_STAGE == lec_hier || $NMA_STAGE == sta_audit || $NMA_STAGE == power || $NMA_STAGE == gls ]] && [[ -f $NMA_OUT/manifest.txt ]]; then
    m_vt=$(grep -oE 'vt=[A-Z]+' "$NMA_OUT/manifest.txt" | head -1 | cut -d= -f2 || true)
    m_corner=$(grep -oE 'corner=[A-Z0-9]+' "$NMA_OUT/manifest.txt" | head -1 | cut -d= -f2 || true)
    if [[ -z ${NMA_VT_SET:-} && -n $m_vt && $m_vt != "${NMA_VT:-SVT}" ]]; then
        export NMA_VT=$m_vt; source "${NMA_PRIVATE_ENV:-$NMA_REPO/asic/private/env.sh}"
    fi
    [[ -n ${NMA_DC_CORNER_SET:-} || -z $m_corner ]] || export NMA_DC_CORNER=$m_corner
    m_prof=$(grep -oE 'profile=[^ ]+' "$NMA_OUT/manifest.txt" | head -1 | cut -d= -f2 || true)
    [[ -z $m_prof ]] || export NMA_PROFILE=$m_prof
    m_params=$(grep -oE 'params=[^ ]+' "$NMA_OUT/manifest.txt" | head -1 | cut -d= -f2 || true)
    [[ -z $m_params ]] || export NMA_PARAMS=$m_params
    if grep -q 'clock_gating=1' "$NMA_OUT/manifest.txt"; then export NMA_FM_CLOCK_GATE=1; fi
fi

if [[ $NMA_STAGE == libs ]]; then
    mkdir -p "$NMA_SRAM_DB_DIR"
    if [[ $NMA_STAGE == power ]]; then
    export NMA_SAIF="$(readlink -f "${NMA_SAIF:?NMA_SAIF=<file.saif> is required}")"
    [[ -f $NMA_SAIF ]] || { echo "no SAIF $NMA_SAIF" >&2; exit 2; }
fi
cd "$NMA_OUT" && lc_shell -f "$NMA_REPO/asic/syn/scripts/sram_lib2db.tcl" | tee lc.log
    exit
fi
if [[ $NMA_STAGE == gls ]]; then
    exec bash "$NMA_REPO/asic/gls/run_gls.sh" "$run"
fi
for v in NMA_STD_DB_$NMA_DC_CORNER NMA_SRAM_DB_$NMA_DC_CORNER NMA_SRAM_WRAPPER NMA_SDC; do
    [[ -n ${!v:-} ]] || { echo "BLOCKED_ENV: $v is unset" >&2; exit 127; }
    for f in ${!v}; do [[ -f $f ]] || { echo "BLOCKED_ENV: $v: no file $f" >&2; exit 127; }; done
done
if [[ $NMA_STAGE == power ]]; then
    export NMA_SAIF="$(readlink -f "${NMA_SAIF:?NMA_SAIF=<file.saif> is required}")"
    [[ -f $NMA_SAIF ]] || { echo "no SAIF $NMA_SAIF" >&2; exit 2; }
fi
cd "$NMA_OUT"
if [[ $NMA_STAGE == sta ]]; then
    for c in ${NMA_PT_CORNERS:-SS125 SSM40 TT25 FFM40 FF125}; do
        NMA_PT_CORNER=$c pt_shell -f "$NMA_REPO/asic/sta/pt.tcl" > "pt_$c.log" 2>&1
        grep -h "^NMA_STA" "pt_$c.log" || { echo "STA failed at $c, see $NMA_OUT/pt_$c.log" >&2; exit 1; }
    done
    exit
fi
if [[ $NMA_STAGE == sta_audit ]]; then
    for c in ${NMA_PT_CORNERS:-SS125}; do
        NMA_PT_CORNER=$c pt_shell -f "$NMA_REPO/asic/sta/pt_cg_audit.tcl" > "pt_audit_$c.log" 2>&1
        grep -h "^NMA_STA_AUDIT" "pt_audit_$c.log" || { echo "STA audit failed at $c, see $NMA_OUT/pt_audit_$c.log" >&2; exit 1; }
    done
    exit
fi
if [[ $NMA_STAGE == lec ]]; then
    export NMA_DC_ROOT="${NMA_DC_ROOT:-$(cd "$(dirname "$(readlink -f "$(command -v dc_shell)")")/.." && pwd)}"
    fm_shell -f "$NMA_REPO/asic/lec/fm.tcl" > fm.log 2>&1 || true
    grep -h "^NMA_LEC" fm.log || { echo "LEC did not finish, see $NMA_OUT/fm.log" >&2; exit 1; }
    grep -q "^NMA_LEC .*result=SUCCEEDED" fm.log || exit 1
    exit
fi
if [[ $NMA_STAGE == lec_hier ]]; then
    export NMA_DC_ROOT="${NMA_DC_ROOT:-$(cd "$(dirname "$(readlink -f "$(command -v dc_shell)")")/.." && pwd)}"
    fm_shell -f "$NMA_REPO/asic/lec/fm_hier.tcl" > fm_hier.log 2>&1 || true
    grep -h "^NMA_LEC_HIER" fm_hier.log || { echo "Hierarchical LEC did not finish, see $NMA_OUT/fm_hier.log" >&2; exit 1; }
    if [[ ${NMA_FM_HIER_MODE:-generate} != generate ]]; then
        grep -q "^NMA_LEC_HIER .*result=SUCCEEDED" fm_hier.log || exit 1
    fi
    exit
fi
if [[ $NMA_STAGE == power ]]; then
    export NMA_WORKLOAD="${NMA_WORKLOAD:-$(basename "$NMA_SAIF" .saif)}"
    export NMA_SAIF_STRIP="${NMA_SAIF_STRIP:-tb_ai_accel_smoke/dut}"
    w="${NMA_SAIF%.saif}.window"
    export NMA_WINDOW_CYCLES="$( [[ -f $w ]] && grep -oE 'cycles=[0-9]+' "$w" | head -1 | cut -d= -f2 || true)"
    for c in ${NMA_POWER_CORNERS:-TT25}; do
        NMA_POWER_CORNER=$c pt_shell -f "$NMA_REPO/asic/power/pt_power.tcl" > "power_${NMA_WORKLOAD}_$c.log" 2>&1
        grep -h "^NMA_POWER" "power_${NMA_WORKLOAD}_$c.log" || { echo "power failed at $c, see $NMA_OUT/power_${NMA_WORKLOAD}_$c.log" >&2; exit 1; }
    done
    exit
fi
{
    rtl_repo="${NMA_RTL_REPO:-$NMA_REPO}"
    python3 "$NMA_REPO/config/scripts/generate_build_config.py" --profile "$NMA_PROFILE" --out-dir "$NMA_OUT/config_gen" > /dev/null
    export NMA_BUILD_TCL="$NMA_OUT/config_gen/nma_build_config.tcl"
    echo "commit=$(git -C "$rtl_repo" rev-parse HEAD)"
    echo "rtl_dirty=$(git -C "$rtl_repo" status --porcelain -- rtl | grep -cE '\.(v|sv|svh)$' || true)"
    echo "rtl_sha256=$(cd "$rtl_repo" && cat $(sed -n 's#^\.\./\.\./##p' "$NMA_REPO/dv/spyglass/a8_rtl.f") "$NMA_REPO/asic/syn/rtl"/ai_*_asic.v | sha256sum | cut -d' ' -f1)"
    echo "stage=$NMA_STAGE profile=$NMA_PROFILE top=$NMA_TOP params=$NMA_PARAMS period_ns=$NMA_PERIOD_NS corner=$NMA_DC_CORNER vt=${NMA_VT:-SVT} compile_opts=$NMA_COMPILE_OPTS clock_gating=$NMA_CLOCK_GATING cg_min_bits=$NMA_CG_MIN_BITS cg_max_fanout=$NMA_CG_MAX_FANOUT"
    echo "tool=$(readlink -f "$(command -v dc_shell)" | grep -oE '[A-Z]-20[0-9.]+(-SP[0-9]+)?' | head -1)"
    echo "started=$(date -u +%FT%TZ)"
} > manifest.txt
set +e
/usr/bin/time -v -o resource.txt dc_shell -f "$NMA_REPO/asic/syn/scripts/dc.tcl" > dc.log 2>&1
rc=$?
set -e
echo "finished=$(date -u +%FT%TZ) exit=$rc" >> manifest.txt
marker=NMA_ELAB_DONE; [[ $NMA_STAGE == compile ]] && marker="NMA_COMPILE_DONE unmapped=0"
if [[ $rc -ne 0 ]] || ! grep -q "^$marker" dc.log; then
    echo "DC $NMA_STAGE failed, see $NMA_OUT/dc.log" >&2; exit 1
fi
cat reports/audit.rpt | head -5
