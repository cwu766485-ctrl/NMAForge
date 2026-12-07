#!/usr/bin/env bash
# usage: regress.sh <repo> <build_dir> <stamp> "<seeds>"
set -e
repo=$1 out=$2 stamp=$3 seeds=$4
top="$repo/runs/compute_cluster_uvm/regress_$stamp"
dbs=()
run() {
    make --no-print-directory run TEST="$1" SEED="$2" RUN_DIR="$top/$1_s$2"
    dbs+=("$top/$1_s$2/cov.vdb")
}
run ccl_smoke_test 1
run ccl_selfcheck_test 1
for s in $seeds; do run ccl_random_test "$s"; done
for s in $seeds; do run ccl_stress_test "$s"; done
for s in $seeds; do run ccl_prot_test "$s"; done
for s in $seeds; do run ccl_parity_test "$s"; done
for s in $seeds; do run ccl_abort_test "$s"; done
urg -full64 -dir "$out/simv.vdb" "${dbs[@]}" -dbname "$out/merged.vdb" -report "$out/urg" -format text > "$out/urg.log" 2>&1 || echo "urg failed, see $out/urg.log"
echo "CCL_REGRESS_PASS runs=${#dbs[@]} dir=$top"
