#!/usr/bin/env bash
# usage: regress.sh <repo> <build_dir> <stamp> "<seeds>" ["<mixed seeds>"]
# Constrained-random first: ccl_mixed_test (TP17/TP18) runs the most seeds.
set -e
fail=0
repo=$1 out=$2 stamp=$3 seeds=$4 mixed_seeds=${5:-"1 2 3 4 5 6 7 8 9 10"}
top="$repo/runs/compute_cluster_uvm/regress_$stamp"
dbs=()
run() {
    if ! make --no-print-directory run TEST="$1" SEED="$2" RUN_DIR="$top/$1_s$2"; then
        echo "CCL_RUN_FAIL $1 seed $2"; fail=$((fail + 1))
    fi
    dbs+=("$top/$1_s$2/cov.vdb")
}
run ccl_smoke_test 1
run ccl_selfcheck_test 1
for s in $seeds; do run ccl_random_test "$s"; done
for s in $seeds; do run ccl_stress_test "$s"; done
for s in $seeds; do run ccl_prot_test "$s"; done
for s in $seeds; do run ccl_parity_test "$s"; done
for s in $seeds; do run ccl_abort_test "$s"; done
for s in $seeds; do run ccl_watchdog_test "$s"; done
for s in $seeds; do run ccl_reset_test "$s"; done
for s in $seeds; do run ccl_opcode_test "$s"; done
for s in $mixed_seeds; do run ccl_mixed_test "$s"; done
for s in $seeds; do run ccl_b2b_test "$s"; done
for s in $seeds; do run ccl_sfu_legacy_test "$s"; done
for s in $seeds; do run ccl_kv_append_test "$s"; done
for s in $seeds; do run ccl_fp_special_test "$s"; done
run ccl_sfu_wd_sweep_test 1
for s in $seeds; do run ccl_sfu_mode_test "$s"; done
run ccl_prio_test 1
for s in $seeds; do run ccl_boundary2_test "$s"; done
for s in $seeds; do run ccl_same_done_test "$s"; done
for s in 1 2; do run ccl_err_sweep_test "$s"; done
for s in $seeds; do run ccl_cov_close_test "$s"; done
for s in $seeds; do run ccl_fsm_close_test "$s"; done
run ccl_prio2_test 1
for s in $seeds; do run ccl_edge_test "$s"; done
run ccl_sfu_phase_test 1
for s in 1 2; do run ccl_cov2_test "$s"; done
for s in 1 2; do run ccl_mx_cov_test "$s"; done
run ccl_boundary_test 1
run ccl_config_test 1
urg -full64 -dir "$out/simv.vdb" "${dbs[@]}" -dbname "$out/merged.vdb" -report "$out/urg" -format text > "$out/urg.log" 2>&1 || echo "urg failed, see $out/urg.log"
# TP14: the two build options. Not merged into the default-build coverage.
extra=0
for cfg in "0 1" "1 0"; do
    set -- $cfg
    make --no-print-directory compile ENABLE_CNM=$1 ENABLE_MATRIX_B_CACHE=$2 > "$top/compile_cnm$1_bc$2.log" 2>&1
    for t in ccl_smoke_test ccl_random_test ccl_opcode_test ccl_mixed_test ccl_config_test ccl_boundary2_test ccl_same_done_test; do
        if ! make --no-print-directory run TEST=$t SEED=1 ENABLE_CNM=$1 ENABLE_MATRIX_B_CACHE=$2 \
            RUN_DIR="$top/cnm$1_bc$2_$t"; then
            echo "CCL_RUN_FAIL $t cnm$1_bc$2"; fail=$((fail + 1))
        fi
        extra=$((extra + 1))
    done
done
total=$(( ${#dbs[@]} + extra ))
if [ "$fail" -ne 0 ]; then
    echo "CCL_REGRESS_FAIL failed=$fail runs=$total dir=$top"; exit 1
fi
echo "CCL_REGRESS_PASS runs=$total default_build=${#dbs[@]} option_builds=$extra dir=$top"
