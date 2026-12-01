#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
out_root="${1:-/tmp/nmaforge-v15-rdc-sanity}"
rm -rf "$out_root"
mkdir -p "$out_root"

if ! command -v spyglass >/dev/null 2>&1; then
  echo "ERROR: SpyGlass is not on PATH" >&2
  exit 127
fi

spyglass -version 2>&1 | tee "$out_root/spyglass-version.txt"

for case_name in clean unsafe corrected; do
    case_root="$out_root/$case_name"
    mkdir -p "$case_root"
    cp "$root/$case_name"/* "$case_root/"
    project="$(basename "$case_root/"/*.prj .prj)"
    start_ns="$(date +%s%N)"
    pushd "$case_root" >/dev/null
    set +e
    /usr/bin/time -v spyglass -batch -project "$project.prj" \
        -goal rdc/rdc_verify_struct >"$case_root/spyglass.log" 2>&1
    status=$?
    set -e
    popd >/dev/null
    end_ns="$(date +%s%N)"
    printf 'case=%s exit=%s wall_ms=%s\n' "$case_name" "$status" \
        "$(( (end_ns - start_ns) / 1000000 ))" | tee "$case_root/result.txt"
    rg -n "Ar_resetcross01|Results Summary|Total[[:space:]]+:|Peak resident|Voluntary|Involuntary|swap" \
        "$case_root" -g '*.log' -g '*.rpt' -g 'result.txt' >> "$case_root/result.txt" || true
    ps -eo pid,ppid,stat,comm,args --forest > "$case_root/processes.txt"
done
