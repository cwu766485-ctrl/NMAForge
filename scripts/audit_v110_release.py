#!/usr/bin/env python3
"""NMAForge V1.10 ASIC Front-End Final Release Integrity Auditor."""

from __future__ import annotations

import hashlib
import json
import re
import subprocess
import sys
from pathlib import Path

EXPECTED_RTL_SHA256 = "dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c"
EXPECTED_RTL_TREE_SHA1 = "ceb4d25f728e9c168849fed0155fc783458cc5a6"

EXPECTED_FILELISTS = [
    ("dv/spyglass/a8_rtl.f", r"^\.\./\.\./(rtl/\S+)$"),
    ("dv/subsystem/top_smoke/sim/ai_accel.f", r"^\.\./\.\./\.\./\.\./(rtl/\S+)$"),
    ("dv/uvm/sim/ai_accel_uvm.f", r"^\.\./\.\./\.\./(rtl/\S+)$"),
    ("fpga/xczu15eg/ai_accel_rtl.tcl", r"(rtl/[^\s\"}\]]+\.(?:v|sv))"),
    ("fpga/xilinx_a7_100t/ai_accel_rtl.tcl", r"(rtl/[^\s\"}\]]+\.(?:v|sv))"),
]

REQUIRED_DELIVERABLES = [
    "README.md",
    "README_ZH.md",
    "CHANGELOG.md",
    "docs/PRODUCT_BASELINE.md",
    "docs/architecture/ARCHITECTURE.md",
    "docs/architecture/COMPUTE_CLUSTER.md",
    "docs/spec/SPEC.md",
    "docs/spec/SPEC_ZH.md",
    "docs/verification/VPLAN.md",
    "docs/verification/TRACEABILITY_MATRIX.md",
    "docs/verification/COVERAGE_REPORT.md",
    "docs/verification/WAIVER_REGISTER.md",
    "docs/verification/VERIFICATION_SUMMARY.md",
    "docs/asic/README.md",
    "docs/asic/PPA_SUMMARY.md",
    "docs/software/README.md",
    "docs/release/REPRODUCIBILITY.md",
    "docs/release/FINAL_RELEASE_MANIFEST.yaml",
    "docs/release/RELEASE_NOTES.md",
    "asic/final_release/V1.10_FINAL_RELEASE_MANIFEST.yaml",
    "asic/final_release/RELEASE_NOTES.md",
    "workloads/README.md",
    "scripts/README.md",
    "scripts/audit_v110_release.py",
]

FORBIDDEN_FOUNDRY_PATTERNS = [
    re.compile(r"BWP7T", re.IGNORECASE),
    re.compile(r"TS1N\d", re.IGNORECASE),
    re.compile(r"TCBN\d", re.IGNORECASE),
    re.compile(r"DF[CS]NQD", re.IGNORECASE),
]

HOST_PATH_PATTERN = re.compile(r"/home/ray/")

V110_CLEAN_PATH_PREFIXES = (
    "rtl/",
    "config/",
    "asic/dft/",
    "asic/final_release/",
    "docs/asic/",
    "docs/release/",
    "docs/software/",
    "scripts/",
    "workloads/",
)

FORBIDDEN_TRACKED_PATHS = [
    re.compile(r"^asic/private/"),
    re.compile(r"^asic/out/"),
    re.compile(r"\.(db|lib|lef|tf|ndm|mw|gds|gdsii|sdf|saif|fsdb)$", re.IGNORECASE),
]


def check_rtl_sha256(repo: Path) -> list[str]:
    errors: list[str] = []
    a8_path = repo / "dv/spyglass/a8_rtl.f"
    rtl_files = [
        repo / line.strip().replace("../../", "")
        for line in a8_path.read_text(encoding="utf-8").splitlines()
        if line.strip() and not line.strip().startswith("#")
    ]
    asic_wrappers = sorted((repo / "asic/syn/rtl").glob("ai_*_asic.v"))
    h = hashlib.sha256()
    for path in rtl_files + asic_wrappers:
        if not path.is_file():
            errors.append(f"Missing RTL file in a8_rtl.f/asic: {path}")
            continue
        h.update(path.read_bytes())
    digest = h.hexdigest()
    if digest != EXPECTED_RTL_SHA256:
        errors.append(
            f"RTL SHA256 mismatch: got {digest}, expected {EXPECTED_RTL_SHA256}"
        )
    else:
        print(f"[PASS] RTL SHA256 matches frozen 7bad77d1 baseline: {digest}")
    return errors


def check_config_profile(repo: Path) -> list[str]:
    errors: list[str] = []
    active = json.loads((repo / "config/nma_build_config.json").read_text(encoding="utf-8"))
    if active.get("default_profile") != "asic_product":
        errors.append(f"config/nma_build_config.json default_profile={active.get('default_profile')} != asic_product")
    prof = json.loads((repo / "config/profiles/asic_product.json").read_text(encoding="utf-8"))
    expected_params = {
        "ENABLE_CNM": 0,
        "ENABLE_MATRIX_B_CACHE": 0,
        "DMA_MAX_BURST_BEATS": 32,
        "SPAD_WORDS_PER_BANK": 32768,
    }
    if prof.get("parameters") != expected_params:
        errors.append(f"asic_product.json parameters mismatch: {prof.get('parameters')}")
    asic = prof.get("asic", {})
    if asic.get("period_ns") != 2.5 or asic.get("dc_period_ns") != 2.1 or asic.get("clock_gating") != 1:
        errors.append(f"asic_product.json asic settings mismatch: {asic}")
    if not errors:
        print("[PASS] Build config profile matches frozen asic_product baseline")
    return errors


def check_filelists(repo: Path) -> list[str]:
    errors: list[str] = []
    sets: dict[str, list[str]] = {}
    for rel, pat in EXPECTED_FILELISTS:
        rx = re.compile(pat)
        items: list[str] = []
        for line in (repo / rel).read_text(encoding="utf-8").splitlines():
            m = rx.search(line.strip())
            if m:
                items.append(m.group(1))
        sets[rel] = sorted(items)
    base_key, base_list = next(iter(sets.items()))
    for rel, items in sets.items():
        if items != base_list:
            errors.append(f"Filelist mismatch: {rel} ({len(items)}) != {base_key} ({len(base_list)})")
    if not errors:
        print(f"[PASS] All 5 RTL filelists synchronized ({len(base_list)} RTL files)")
    return errors


def check_deliverables(repo: Path) -> list[str]:
    errors: list[str] = []
    for rel in REQUIRED_DELIVERABLES:
        p = repo / rel
        if not p.is_file() or p.stat().st_size == 0:
            errors.append(f"Missing or empty deliverable: {rel}")
    if not errors:
        print(f"[PASS] All {len(REQUIRED_DELIVERABLES)} required V1.10 deliverables present")
    return errors


def check_leaks(repo: Path) -> list[str]:
    errors: list[str] = []
    res = subprocess.run(
        ["git", "-C", str(repo), "ls-files"],
        capture_output=True,
        text=True,
        check=True,
    )
    tracked = res.stdout.splitlines()
    for rel in tracked:
        for rx in FORBIDDEN_TRACKED_PATHS:
            if rx.search(rel):
                errors.append(f"Forbidden tracked path: {rel}")
    # Also scan V1.10 release docs/scripts/config (plus tracked files excluding historical archives)
    scan_targets = set(tracked) | set(REQUIRED_DELIVERABLES)
    for rel in sorted(scan_targets):
        if rel == "scripts/audit_v110_release.py":
            continue
        p = repo / rel
        if not p.is_file():
            continue
        try:
            text = p.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        for idx, line in enumerate(text.splitlines(), 1):
            for rx in FORBIDDEN_FOUNDRY_PATTERNS:
                if rx.search(line):
                    errors.append(f"Foundry pattern {rx.pattern!r} in {rel}:{idx}")
            if (rel in REQUIRED_DELIVERABLES or rel.startswith(V110_CLEAN_PATH_PREFIXES)) and HOST_PATH_PATTERN.search(line):
                errors.append(f"Host path '/home/ray/' in {rel}:{idx}")
    if not errors:
        print("[PASS] Zero foundry/PDK cell names, host paths, or private files detected")
    return errors


def check_rtl_unification_metadata(repo: Path) -> list[str]:
    errors: list[str] = []
    tree_res = subprocess.run(
        ["git", "-C", str(repo), "rev-parse", "HEAD:rtl"],
        capture_output=True,
        text=True,
        check=True,
    )
    tree_sha = tree_res.stdout.strip()
    if tree_sha != EXPECTED_RTL_TREE_SHA1:
        errors.append(f"HEAD:rtl tree SHA1 mismatch: {tree_sha} != {EXPECTED_RTL_TREE_SHA1}")

    gls_manifest = json.loads((repo / "asic/gls/config/release_manifest.yaml").read_text(encoding="utf-8"))
    if gls_manifest.get("rtl_sha256") != EXPECTED_RTL_SHA256:
        errors.append("asic/gls/config/release_manifest.yaml rtl_sha256 mismatch")
    if gls_manifest.get("branch_head_rtl_sha256") != EXPECTED_RTL_SHA256:
        errors.append("asic/gls/config/release_manifest.yaml branch_head_rtl_sha256 mismatch")
    if gls_manifest.get("rtl_hash_unified") is not True:
        errors.append("asic/gls/config/release_manifest.yaml rtl_hash_unified is not True")

    compile_sh = (repo / "asic/gls/scripts/compile.sh").read_text(encoding="utf-8")
    if 'rtl_commit="HEAD"' not in compile_sh:
        errors.append('asic/gls/scripts/compile.sh does not default rtl_commit="HEAD"')

    rel_m = (repo / "docs/release/FINAL_RELEASE_MANIFEST.yaml").read_text(encoding="utf-8")
    asic_m = (repo / "asic/final_release/V1.10_FINAL_RELEASE_MANIFEST.yaml").read_text(encoding="utf-8")
    if rel_m != asic_m:
        errors.append("docs/release/FINAL_RELEASE_MANIFEST.yaml != asic/final_release/V1.10_FINAL_RELEASE_MANIFEST.yaml")
    m_obj = json.loads(rel_m)
    if m_obj.get("rtl_sha256_unified") != EXPECTED_RTL_SHA256 or m_obj.get("rtl_sha256_branch_head") != EXPECTED_RTL_SHA256:
        errors.append("FINAL_RELEASE_MANIFEST.yaml unified/branch_head RTL SHA256 mismatch")

    if not errors:
        print(f"[PASS] RTL unification metadata & HEAD:rtl tree ({tree_sha}) verified")
    return errors


def main() -> int:
    repo = Path(__file__).resolve().parents[1]
    all_errors: list[str] = []
    all_errors.extend(check_rtl_sha256(repo))
    all_errors.extend(check_rtl_unification_metadata(repo))
    all_errors.extend(check_config_profile(repo))
    all_errors.extend(check_filelists(repo))
    all_errors.extend(check_deliverables(repo))
    all_errors.extend(check_leaks(repo))
    if all_errors:
        for err in all_errors:
            print(f"[FAIL] {err}", file=sys.stderr)
        return 1
    print("NMA_V110_RELEASE_AUDIT_PASS")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
