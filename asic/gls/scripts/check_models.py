#!/usr/bin/env python3
"""Audit gate-level netlist leaf cells against staged PDK/SRAM Verilog models."""

import argparse
import csv
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path
from typing import Dict, List, Set, Tuple

VERILOG_KEYWORDS = {
    "module", "endmodule", "macromodule", "input", "output", "inout",
    "wire", "reg", "integer", "real", "time", "parameter", "localparam",
    "defparam", "assign", "always", "initial", "begin", "end", "if", "else",
    "case", "casex", "casez", "default", "endcase", "for", "while", "repeat",
    "forever", "generate", "endgenerate", "genvar", "function", "endfunction",
    "task", "endtask", "specify", "endspecify", "supply0", "supply1", "tri",
    "tri0", "tri1", "wand", "wor", "buf", "not", "and", "or", "nand", "nor",
    "xor", "xnor", "bufif0", "bufif1", "notif0", "notif1", "tran", "pullup",
    "pulldown", "primitive", "endprimitive", "table", "endtable", "posedge",
    "negedge", "edge", "signed", "unsigned", "specparam", "celldefine",
    "endcelldefine",
}


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def load_private_env(repo: Path) -> Tuple[List[Path], List[Path]]:
    std_vlg = os.environ.get("NMA_STD_VLG", "").strip()
    sram_vlg = os.environ.get("NMA_SRAM_VLG", "").strip()
    if not std_vlg or not sram_vlg:
        priv = Path(os.environ.get("NMA_PRIVATE_ENV", repo / "asic/private/env.sh"))
        if not priv.exists():
            raise FileNotFoundError(f"Missing private env script: {priv}")
        cmd = (
            f'source "{priv}" >/dev/null 2>&1 && '
            'printf "%s\\n%s\\n" "${NMA_STD_VLG:-}" "${NMA_SRAM_VLG:-}"'
        )
        res = subprocess.run(
            ["bash", "-c", cmd],
            check=True,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            universal_newlines=True,
        )
        lines = res.stdout.splitlines()
        std_vlg = lines[0].strip() if len(lines) > 0 else ""
        sram_vlg = lines[1].strip() if len(lines) > 1 else ""
    std_paths = [Path(p) for p in std_vlg.split() if p]
    sram_paths = [Path(p) for p in sram_vlg.split() if p]
    return std_paths, sram_paths


def strip_comments(text: str) -> str:
    text = re.sub(r"/\*.*?\*/", " ", text, flags=re.S)
    text = re.sub(r"//.*", "", text)
    return text


def parse_defined_modules(path: Path) -> Set[str]:
    text = strip_comments(path.read_text(errors="replace"))
    return set(re.findall(r"(?m)^\s*(?:module|macromodule)\s+([A-Za-z_][A-Za-z0-9_$]*)\b", text))


def parse_netlist_modules_and_insts(netlist: Path) -> Tuple[Set[str], Dict[str, int]]:
    defined: Set[str] = set()
    inst_counts: Dict[str, int] = {}
    mod_re = re.compile(r"^\s*module\s+([A-Za-z_][A-Za-z0-9_$]*)\b")
    inst_re = re.compile(
        r"^\s*([A-Za-z_][A-Za-z0-9_$]*)\s+([A-Za-z_][A-Za-z0-9_$\[\]]*)\s*\("
    )
    in_block_comment = False
    with netlist.open("r", errors="replace") as f:
        for raw in f:
            line = raw
            if in_block_comment:
                if "*/" in line:
                    line = line.split("*/", 1)[1]
                    in_block_comment = False
                else:
                    continue
            if "/*" in line:
                before, after = line.split("/*", 1)
                if "*/" in after:
                    line = before + " " + after.split("*/", 1)[1]
                else:
                    line = before
                    in_block_comment = True
            if "//" in line:
                line = line.split("//", 1)[0]
            m = mod_re.match(line)
            if m:
                defined.add(m.group(1))
                continue
            im = inst_re.match(line)
            if im:
                cell = im.group(1)
                if cell not in VERILOG_KEYWORDS:
                    inst_counts[cell] = inst_counts.get(cell, 0) + 1
    return defined, inst_counts


def symlink_force(link_path: Path, target: Path) -> None:
    link_path.parent.mkdir(parents=True, exist_ok=True)
    if link_path.is_symlink() or link_path.exists():
        link_path.unlink()
    link_path.symlink_to(target.resolve())


def main() -> int:
    repo = Path(__file__).resolve().parents[3]
    gls_root = repo / "asic/gls"

    ap = argparse.ArgumentParser(description="Audit and stage GLS netlist & models.")
    ap.add_argument(
        "--netlist",
        type=Path,
        default=repo / "asic/out/r17_top_2p5ns_lec_friendly_cg/netlist/ai_accel_top.v",
    )
    ap.add_argument(
        "--manifest",
        type=Path,
        default=gls_root / "config/release_manifest.yaml",
    )
    ap.add_argument("--stage", action="store_true", help="Stage local gitignored symlinks")
    ap.add_argument(
        "--out-summary",
        type=Path,
        default=gls_root / "reports/model_check_summary.json",
    )
    ap.add_argument(
        "--out-private-csv",
        type=Path,
        default=gls_root / "reports/cell_model_audit_private.csv",
    )
    args = ap.parse_args()

    if not args.netlist.exists():
        print(f"ERROR: Netlist not found: {args.netlist}", file=sys.stderr)
        return 2

    manifest = json.loads(args.manifest.read_text())
    expected_sha = manifest.get("netlist_sha256", "")
    actual_sha = sha256_file(args.netlist)
    sha_match = (expected_sha == "" or actual_sha == expected_sha)

    std_paths, sram_paths = load_private_env(repo)
    for p in std_paths + sram_paths:
        if not p.exists():
            print(f"ERROR: Model file not found: {p}", file=sys.stderr)
            return 2

    rvt_mods: Set[str] = set()
    lvt_mods: Set[str] = set()
    sram_mods: Set[str] = set()

    rvt_files: List[Path] = []
    lvt_files: List[Path] = []
    for p in std_paths:
        mods = parse_defined_modules(p)
        if "lvt" in p.name.lower() or "shim" in p.name.lower():
            lvt_mods |= mods
            lvt_files.append(p)
        else:
            rvt_mods |= mods
            rvt_files.append(p)

    for p in sram_paths:
        sram_mods |= parse_defined_modules(p)

    defined_in_netlist, inst_counts = parse_netlist_modules_and_insts(args.netlist)
    external_cells = {
        cell: cnt
        for cell, cnt in inst_counts.items()
        if cell not in defined_in_netlist
    }

    class_counts = {
        "STDCELL_RVT": 0,
        "STDCELL_LVT_SHIM": 0,
        "ICG_CELL": 0,
        "SRAM_MACRO": 0,
        "MISSING": 0,
    }
    class_instances = {k: 0 for k in class_counts}
    missing_cells: List[str] = []
    audit_rows: List[Tuple[str, str, int, str]] = []

    for cell, cnt in sorted(external_cells.items()):
        if cell in sram_mods:
            cls, src = "SRAM_MACRO", "models/sram"
        elif cell in lvt_mods:
            cls, src = "STDCELL_LVT_SHIM", "models/lvt_compat"
        elif cell in rvt_mods:
            if cell.startswith("CKLNQ") or cell.startswith("CKLHQ"):
                cls, src = "ICG_CELL", "models/stdcell"
            else:
                cls, src = "STDCELL_RVT", "models/stdcell"
        else:
            cls, src = "MISSING", "MISSING"
            missing_cells.append(cell)

        class_counts[cls] += 1
        class_instances[cls] += cnt
        audit_rows.append((cell, cls, cnt, src))

    if args.stage:
        symlink_force(gls_root / "netlist/npu_mapped.v", args.netlist)
        staged_list: List[str] = []
        for p in rvt_files:
            dst = gls_root / "models/stdcell" / p.name
            symlink_force(dst, p)
            staged_list.append(f"$NMA_GLS_ROOT/models/stdcell/{p.name}")
        for p in lvt_files:
            dst = gls_root / "models/lvt_compat" / p.name
            symlink_force(dst, p)
            staged_list.append(f"$NMA_GLS_ROOT/models/lvt_compat/{p.name}")
        for p in sram_paths:
            dst = gls_root / "models/sram" / p.name
            symlink_force(dst, p)
            staged_list.append(f"$NMA_GLS_ROOT/models/sram/{p.name}")

        work_dir = gls_root / "work"
        work_dir.mkdir(parents=True, exist_ok=True)
        (work_dir / "staged_models.f").write_text("\n".join(staged_list) + "\n")

    args.out_private_csv.parent.mkdir(parents=True, exist_ok=True)
    with args.out_private_csv.open("w", newline="") as f:
        w = csv.writer(f)
        w.writerow(["cell_name", "cell_class", "instance_count", "model_source"])
        w.writerows(audit_rows)

    status = "PASS" if (sha_match and class_counts["MISSING"] == 0) else "FAIL"
    summary = {
        "release_id": manifest.get("release_id"),
        "baseline_run": manifest.get("baseline_run"),
        "netlist_sha256": actual_sha,
        "netlist_sha256_match": sha_match,
        "netlist_submodules": len(defined_in_netlist),
        "unique_external_leaf_cells": len(external_cells),
        "total_external_leaf_instances": sum(external_cells.values()),
        "cell_types_by_class": class_counts,
        "cell_instances_by_class": class_instances,
        "missing_count": class_counts["MISSING"],
        "status": status,
    }
    args.out_summary.parent.mkdir(parents=True, exist_ok=True)
    args.out_summary.write_text(json.dumps(summary, indent=2) + "\n")

    print(
        f"NMA_GLS_MODEL_CHECK status={status} sha_match={sha_match} "
        f"leaf_types={len(external_cells)} leaf_insts={sum(external_cells.values())} "
        f"missing={class_counts['MISSING']}"
    )
    if status != "PASS":
        if not sha_match:
            print(f"SHA256 mismatch: expected {expected_sha}, got {actual_sha}", file=sys.stderr)
        if missing_cells:
            print(f"Missing cells: {', '.join(missing_cells[:10])}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
