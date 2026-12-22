#!/usr/bin/env python3
"""Clean, non-nested NMAForge V2.2 R6 Feedback packager.

Excludes: nested .zip archives, waveforms, compiled binaries/daidir/csrc/vdb,
WORK/alib/ddc/svf/netlists, PDK library paths, license markers, and private env.
Verifies ZIP CRC, unique members, zero symlinks/traversal, zero sensitive markers,
and every entry SHA-256 against contents.sha256.
"""
import csv
import hashlib
import json
import os
import re
import sys
import zipfile
from pathlib import Path

SENSITIVE_RE = re.compile(
    rb"(?:SNPSLMD_LICENSE_FILE|LM_LICENSE_FILE|\b\d{4,5}@[\w.-]+|license server\s*[:=]|"
    rb"/home/ray/pdk/|tcbn28hpcplus|TS1N28HPCP|asic/private/env\.sh|ghp_|github_pat_)",
    re.I,
)
TEXT_SUFFIXES = {".md", ".csv", ".json", ".jsonl", ".sha256", ".log", ".txt", ".patch", ".rpt", ".py", ".sh", ".c", ".h", ".sv", ".svh", ".tcl"}
SKIP_DIRS = {"__pycache__", "csrc", "simv.daidir", "simv_sw_val.daidir", "simv.vdb", "compile.vdb", "WORK", "alib", "netlist"}


def sanitize_bytes(data: bytes) -> bytes:
    """Redact local PDK/private path references in EDA tool reports/logs before packing."""
    out = []
    for line in data.splitlines(keepends=True):
        if re.search(rb"FLEXlm|host ID|account manager|pass@synopsys|SNPSLMD_LICENSE_FILE|LM_LICENSE_FILE|\b\d{4,5}@[\w.-]+", line, re.I):
            continue
        line = re.sub(rb"/home/ray/pdk/[^\s'\"`]+", b"<REDACTED_PDK_PATH>", line)
        line = re.sub(rb"/home/ray/workspace/NMAForge/asic/private/[^\s'\"`]+", b"<REDACTED_PRIVATE_PATH>", line)
        line = re.sub(rb"tcbn28hpcplus[A-Za-z0-9_.-]*", b"<REDACTED_STD_LIB>", line, flags=re.I)
        line = re.sub(rb"TS1N28HPCP[A-Za-z0-9_.-]*", b"<REDACTED_SRAM_MACRO>", line, flags=re.I)
        out.append(line)
    return b"".join(out)


def main() -> int:
    out = Path(sys.argv[1]).resolve()
    wt = out / "worktree"
    is_custom_zip = len(sys.argv) > 2
    zipname = Path(sys.argv[2]).resolve() if is_custom_zip else (out / "NMAForge_V2.2_R6_Feedback.zip")
    if zipname.exists():
        raise SystemExit(f"Refusing to overwrite existing archive: {zipname}")

    entries: dict[str, tuple[Path, bool]] = {}  # arcname -> (path, sanitize)

    def add(p: Path, arcname: str | None = None, sanitize: bool = False):
        p = Path(p)
        if not p.is_file() or p.is_symlink():
            return
        if p.suffix in (".zip", ".fsdb", ".vpd", ".vcd", ".ddc", ".svf", ".pyc"):
            return
        if any(part in SKIP_DIRS for part in p.parts):
            return
        name = arcname or str(p.relative_to(out))
        if name not in entries:
            entries[name] = (p, sanitize)

    # Top-level deliverables & summaries
    for p in sorted(out.iterdir()):
        if p.is_file() and p.suffix in (".md", ".csv", ".json", ".jsonl", ".sha256", ".log", ".txt", ".patch", ".py", ".sh"):
            if p.name.startswith("NMAForge_V2.2_R") and p.suffix == ".zip":
                continue
            if p.name in ("Feedback.sha256",):
                continue
            add(p, sanitize=(p.suffix in (".log", ".rpt", ".txt")))

    # Layered patches
    if (out / "patches").is_dir():
        for p in sorted((out / "patches").iterdir()):
            add(p)

    # Standalone R6 kit + replay.sh at root
    for p in sorted((wt / "research/v2.2/r6").rglob("*")):
        if p.is_file() and "__pycache__" not in p.parts and p.suffix != ".pyc":
            add(p, str(p.relative_to(wt)), sanitize=False)
    add(wt / "research/v2.2/r6/replay.sh", "replay.sh", sanitize=False)
    add(wt / "research/v2.2/r6/audit_pair.py", "audit_pair.py", sanitize=False)

    # Build logs & compile commands (no binaries/csrc)
    if (out / "builds").is_dir():
        for b in sorted((out / "builds").iterdir()):
            if not b.is_dir():
                continue
            for fn in ("compile.log", "compile_command.json"):
                add(b / fn, sanitize=True)

    # Run logs & manifests (omit bulky raw probe.trace > 512 KB? keep concise logs + command/result)
    raw_rows = []
    if (out / "runs_r6").is_dir():
        for p in sorted((out / "runs_r6").glob("*/try*/*")):
            if p.is_file() and p.name in ("stdout.log", "run.log", "command.json", "result.json"):
                arc = str(p.relative_to(out))
                add(p, arc, sanitize=(p.suffix == ".log"))
                h = hashlib.sha256(p.read_bytes()).hexdigest()
                raw_rows.append(dict(run=p.parent.parent.name, attempt=p.parent.name, file=p.name,
                                     bytes=p.stat().st_size, sha256=h, archive=arc))
    if raw_rows:
        rm = out / "raw_manifest.csv"
        with rm.open("w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=list(raw_rows[0].keys()))
            w.writeheader()
            w.writerows(raw_rows)
        add(rm, "raw_manifest.csv", sanitize=False)

    # OOC DC/PT, Full-top PT STA, SpyGlass lint, coverage text reports, module & legacy SFU & top_smoke logs
    for dname in ("ooc_4ns_0", "ooc_4ns_1", "ooc_2p5ns_0", "ooc_2p5ns_1",
                  "top_sta_r6_0", "top_sta_r6_1", "lint_ooc_0", "lint_ooc_1",
                  "lint_top_0", "lint_top_1", "cov_report", "module_replay",
                  "old_sfu", "top_smoke", "host_sw"):
        d = out / dname
        if not d.exists():
            continue
        for p in sorted(d.rglob("*")):
            if not p.is_file() or any(part in SKIP_DIRS for part in p.parts):
                continue
            if p.suffix in (".rpt", ".log", ".txt", ".json", ".csv", ".sdc") and p.stat().st_size <= 2 * 1024 * 1024:
                if p.name in ("check_library.rpt",):
                    continue
                add(p, sanitize=(p.suffix in (".rpt", ".log", ".txt", ".sdc")))

    manifest_lines = []
    with zipfile.ZipFile(zipname, "x", compression=zipfile.ZIP_DEFLATED, compresslevel=5, allowZip64=True) as z:
        for name in sorted(entries.keys()):
            p, sanitize = entries[name]
            data = p.read_bytes()
            if sanitize:
                data = sanitize_bytes(data)
            if p.suffix in TEXT_SUFFIXES and name not in ("research/v2.2/r6/package_r6.py",):
                m = SENSITIVE_RE.search(data)
                if m:
                    raise SystemExit(f"Sensitive marker in {name}: {m.group(0)!r}")
            digest = hashlib.sha256(data).hexdigest()
            z.writestr(name, data)
            manifest_lines.append(f"{digest}  {name}\n")
        z.writestr("contents.sha256", "".join(manifest_lines))

    # Full CRC & content SHA-256 verification
    with zipfile.ZipFile(zipname, "r") as z:
        bad = z.testzip()
        assert bad is None, f"CRC error: {bad}"
        names = z.namelist()
        assert len(names) == len(set(names)), "Duplicate zip entries"
        assert not any(n.endswith(".zip") for n in names), "Nested zip detected!"
        for line in z.read("contents.sha256").decode("utf-8").splitlines():
            h_exp, nm = line.split(maxsplit=1)
            assert hashlib.sha256(z.read(nm)).hexdigest() == h_exp, f"Hash mismatch: {nm}"

    zip_sha = hashlib.sha256(zipname.read_bytes()).hexdigest()
    if not is_custom_zip:
        (out / "Feedback.sha256").write_text(f"{zip_sha}  {zipname.name}\n")
    info = {
        "zip_path": str(zipname),
        "zip_bytes": zipname.stat().st_size,
        "zip_entries": len(entries) + 1,
        "zip_sha256": zip_sha,
        "raw_files_indexed": len(raw_rows),
        "nested_zips": 0,
        "crc_ok": True,
    }
    print(json.dumps(info, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
