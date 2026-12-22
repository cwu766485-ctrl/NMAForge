#!/usr/bin/env bash
set -euo pipefail
# Arguments: verified repository, new OUT already created, R4 archive.
repo=$(realpath "$1")
export OUT=$(realpath "$2") WT="$(realpath "$2")/worktree" B="$(realpath "$2")/r4_input" PYTHONDONTWRITEBYTECODE=1
PIN=b6b5ec8276981c627ea4b1c92346a111a5e0d245
test ! -e "$WT"
python3 "$OUT/preflight_r4.py" "$3" "$B" | tee "$OUT/preflight_r4.log"
(cd "$B" && sha256sum -c contents.sha256) > "$OUT/r4_contents.log"
python3 "$B/check_r3.py" "$B/R3_Feedback.zip" "$OUT/r3_input" > "$OUT/r3_preflight.log"
python3 "$OUT/r3_input/preflight.py" "$OUT/r3_input/R2_Feedback.zip" "$OUT/r2_input" > "$OUT/r2_preflight.log"
git -C "$repo" -c core.autocrlf=false worktree add --detach "$WT" "$PIN"
cd "$WT"
git apply "$OUT/r2_input/study.patch"
mkdir -p research
cp -R "$OUT/r2_input/research/v2.2" research/
sha256sum -c "$OUT/r2_input/source.sha256" > "$OUT/r2_source.log"
git apply "$OUT/r3_input/r3a.patch"
cp -R "$OUT/r3_input/research/v2.2/r3" research/v2.2/
sha256sum -c "$OUT/r3_input/source.sha256" > "$OUT/r3_source.log"
cp -R "$B/research/v2.2/r4" research/v2.2/
for p in r3_restore r4_a r4_c r4_b r4_c_lifecycle r4_c_session r4_c_retry r4_c_full r4_c_version r4_b_faults r4_c_cache_life r4_c_generation_log; do
  git apply --check "$B/$p.patch"
  git apply "$B/$p.patch"
done
sha256sum -c "$B/source.sha256" > "$OUT/r4_source.log"
git diff --check
