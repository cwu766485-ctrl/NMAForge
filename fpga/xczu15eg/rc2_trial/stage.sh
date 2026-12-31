#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 ]]; then
    printf 'Usage: %s NEW_STAGE_DIRECTORY\n' "$0" >&2
    exit 2
fi

revision=51a28a9ad1a175d5923bc6cc15affbcaaed1bb88
here=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo=$(git -C "$here" rev-parse --show-toplevel)
stage=$1
mkdir -- "$stage"
mkdir -- "$stage/src"
git -C "$repo" archive "$revision" config fpga/xczu15eg rtl |
    tar -xf - -C "$stage/src"
printf '%s\n' "$revision" > "$stage/source_revision.txt"
(
    cd -- "$stage/src"
    find config fpga/xczu15eg rtl -type f -print0 |
        LC_ALL=C sort -z |
        xargs -0 sha256sum
) > "$stage/source_sha256.txt"
python3 - "$stage/src" <<'PYTHON'
import hashlib
import sys
from pathlib import Path

root = Path(sys.argv[1])
fingerprint = hashlib.sha256()
for path in sorted((root / "rtl").rglob("*")):
    if path.is_file():
        fingerprint.update(path.relative_to(root).as_posix().encode())
        fingerprint.update(bytes(1))
        fingerprint.update(hashlib.sha256(path.read_bytes()).digest())
expected = "c22c275d4da6297ff6606db479f11fb6051203572ac6c09f06c955a11531d071"
actual = fingerprint.hexdigest()
if actual != expected:
    raise SystemExit(f"RTL tree mismatch: {actual}")
print(f"Verified archived RTL fingerprint {actual}")
PYTHON
cp -- "$here/run-once.ps1" "$here/routed-reports.tcl" "$stage/"
printf 'Staged %s in %s\n' "$revision" "$stage"
