#!/usr/bin/env bash
# Standalone NMAForge V2.2 R6 RC1 replay script.
# Restores purely from PIN + patches/01..05 + research/v2.2/r6 (zero old OUT dependency).
# Usage: bash replay.sh <git_repo_with_PIN> <new_out_dir> [smoke|main|regression|all|resume]
set -euo pipefail

BUNDLE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(realpath "$1")"
OUT="$(realpath -m "$2")"
MODE="${3:-smoke}"
PIN="b6b5ec8276981c627ea4b1c92346a111a5e0d245"
export OUT WT="$OUT/worktree" PYTHONDONTWRITEBYTECODE=1

if [[ "$MODE" == "resume" ]]; then
    test -d "$WT"
    cd "$WT"
    python3 -u research/v2.2/r6/rc1_runner.py all --out "$OUT"
    exit 0
fi

test ! -e "$OUT"
mkdir -p "$OUT"
git -C "$REPO" cat-file -e "$PIN^{commit}"
git -C "$REPO" -c core.autocrlf=false worktree add --detach "$WT" "$PIN"

cd "$WT"
while IFS= read -r p; do
    [[ -z "$p" || "$p" == \#* ]] && continue
    echo "[REPLAY] Applying patch: $p"
    git apply --check "$BUNDLE/patches/$p"
    git apply "$BUNDLE/patches/$p"
done < "$BUNDLE/patches/PATCH_ORDER.txt"

mkdir -p research/v2.2
cp -R "$BUNDLE/research/v2.2/r6" research/v2.2/
git diff --check

if [[ -f "$BUNDLE/r6_source.sha256" ]]; then
    sha256sum -c "$BUNDLE/r6_source.sha256" > "$OUT/replay_source_sha256.log"
fi

# Host C strict builds & tests
make -C sw test BUILD_DIR=../../host_sw > "$OUT/replay_host_sw.log" 2>&1
gcc -std=c11 -O2 -Wall -Wextra -Werror -Isw/include sw/runtime/nma_layout.c research/v2.2/r6/test_pack5.c -o "$OUT/test_pack5"
"$OUT/test_pack5" > "$OUT/replay_test_pack5.log"
gcc -std=c11 -O2 -Wall -Wextra -Werror -Isw/include sw/driver/nma_driver.c sw/golden/nma_golden.c sw/hal/mock/nma_hal_mock.c sw/runtime/nma_layout.c sw/runtime/nma_spad_alloc.c sw/runtime/nma_runtime.c sw/operators/nma_ops_matrix.c sw/operators/nma_ops_fp.c sw/operators/nma_ops_cnn.c sw/operators/nma_ops_sfu.c sw/operators/nma_ops_kv.c sw/operators/nma_ops_transformer.c sw/models/nma_model_tiny_gpt2.c sw/models/nma_model_tiny_vit.c sw/benchmark/nma_cpu_baseline.c sw/benchmark/nma_benchmark.c research/v2.2/r6/test_rc1_host.c -o "$OUT/test_rc1_host"
"$OUT/test_rc1_host" > "$OUT/replay_test_rc1_host.log"
python3 research/v2.2/r6/audit_pair.py --selftest > "$OUT/replay_audit_pair.log"

# VCS builds & requested verification stage
python3 -u research/v2.2/r6/rc1_runner.py build --out "$OUT"
if [[ "$MODE" == "smoke" ]]; then
    python3 -u research/v2.2/r6/rc1_runner.py smoke --out "$OUT"
    python3 -u research/v2.2/r6/rc1_runner.py main --out "$OUT"
elif [[ "$MODE" == "main" ]]; then
    python3 -u research/v2.2/r6/rc1_runner.py main --out "$OUT"
elif [[ "$MODE" == "regression" ]]; then
    python3 -u research/v2.2/r6/rc1_runner.py smoke --out "$OUT"
    python3 -u research/v2.2/r6/rc1_runner.py main --out "$OUT"
    python3 -u research/v2.2/r6/rc1_runner.py regression --out "$OUT"
    python3 -u research/v2.2/r6/mutation_r6.py "$OUT"
    python3 -u research/v2.2/r6/audit_r6.py "$OUT"
elif [[ "$MODE" == "all" ]]; then
    python3 -u research/v2.2/r6/rc1_runner.py all --out "$OUT"
    python3 -u research/v2.2/r6/mutation_r6.py "$OUT"
    python3 -u research/v2.2/r6/audit_r6.py "$OUT"
else
    echo "Unknown mode: $MODE" >&2
    exit 2
fi
git diff --check
echo "[REPLAY_PASS] mode=$MODE out=$OUT"
