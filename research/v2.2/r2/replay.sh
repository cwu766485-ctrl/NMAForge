#!/usr/bin/env bash
set -euo pipefail
bundle=$(cd "$(dirname "$0")" && pwd)
repo=$(git -C "${1:-.}" rev-parse --show-toplevel)
pin=b6b5ec8276981c627ea4b1c92346a111a5e0d245
base=$(realpath "${2:-/tmp}")
out=$(mktemp -d "$base/v22_r2_XXXXXXXX")
echo "OUT=$out"
export PYTHONDONTWRITEBYTECODE=1
(cd "$bundle" && sha256sum -c contents.sha256 >/dev/null)
git -C "$repo" -c core.autocrlf=false worktree add --detach "$out/worktree" "$pin"
cd "$out/worktree"
test "$(git rev-parse HEAD)" = "$pin"
k=research/v2.2/r2
make -C sw test BUILD_DIR=../../host_pin > "$out/host_pin.log" 2>&1
python3 -u dv/system/sw_validation/scripts/run_sw_regress.py --profile asic_product --long-task --jobs "${R2_JOBS:-2}" --out "$out/original" --cases phase10:506:20261218 phase10:507:20261218 > "$out/original.log" 2>&1
git apply --check "$bundle/study.patch"
git apply "$bundle/study.patch"
mkdir -p research
cp -R "$bundle/research/v2.2" research/
sha256sum -c "$bundle/source.sha256" > "$out/verified.log"
bash "$k/host.sh" "$out" > "$out/host.log" 2>&1
for build in probe clean; do
  python3 -u "$k/run_r2.py" "$out" "$build" > "$out/$build.log" 2>&1
done
python3 -u "$k/run_r2.py" "$out" run | tee "$out/run.log"
python3 "$k/test_audit.py" -v
python3 "$k/collect.py" "$out"
python3 "$k/report.py" "$out"
git diff --exit-code "$pin" -- rtl sw/golden dv/uvm dv/system/sw_validation/checkers
git diff --check
echo "DONE $out"
