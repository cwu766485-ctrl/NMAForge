#!/usr/bin/env python3
"""Extract R23 Compute Cluster hierarchical Area and Power from r17 CG & Base reports."""
import os
import re
import sys

TARGETS = [
    ("Full NPU", "ai_accel_top"),
    ("Compute Cluster", "compute_cluster_u"),
    ("Matrix Core", "compute_cluster_u/tensor_matrix_u"),
    ("Scalar INT8", "compute_cluster_u/core_u"),
    ("Mixed Precision FPU", "compute_cluster_u/mixed_precision_dot_core_u"),
    ("SFU", "compute_cluster_u/tensor_sfu_u"),
    ("CNN", "compute_cluster_u/conv_linebuffer_u"),
    ("KV Cache", "compute_cluster_u/kv_cache_u"),
]


def parse_area_hier(path):
    res = {}
    with open(path, "r") as f:
        for line in f:
            s = line.strip()
            if not s or s.startswith("*") or s.startswith("-") or s.startswith("Hierarchy"):
                continue
            parts = s.split()
            if len(parts) >= 6:
                try:
                    hier = parts[0]
                    tot = float(parts[1])
                    pct = float(parts[2])
                    comb = float(parts[3])
                    seq = float(parts[4])
                    macro = float(parts[5])
                    res[hier] = (tot, pct, comb, seq, macro)
                except ValueError:
                    pass
    return res


def parse_power_hier(path):
    res = {}
    stack = []
    with open(path, "r") as f:
        for line in f:
            if not line.strip() or line.lstrip().startswith("*") or line.lstrip().startswith("-") or line.lstrip().startswith("Hierarchy"):
                continue
            m = re.match(r"^(\s*)([^\s(]+)(?:\s+\([^)]+\))?\s+([-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)\s+([-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)\s+([-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)\s+([-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)\s+(\d+(?:\.\d+)?)", line)
            if not m:
                continue
            indent = len(m.group(1))
            name = m.group(2)
            vals = tuple(float(m.group(i)) for i in range(3, 8))  # Int, Switch, Leak, Total, %
            while stack and stack[-1][0] >= indent:
                stack.pop()
            stack.append((indent, name))
            if len(stack) == 1:
                full = name
            else:
                full = "/".join(x[1] for x in stack[1:])
            res[full] = vals
    return res


def main():
    repo = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
    cg_dir = os.path.join(repo, "asic", "out", "r17_top_2p5ns_lec_friendly_cg")
    base_dir = os.path.join(repo, "asic", "out", "r17_top_2p5ns_lec_friendly_base")

    cg_area = parse_area_hier(os.path.join(cg_dir, "reports", "area_hier.rpt"))
    base_area = parse_area_hier(os.path.join(base_dir, "reports", "area_hier.rpt"))

    print("=== AREA (um^2) [r17 CG vs r17 Base] ===")
    print(f"{'Module':<20} {'CG_Total':>12} {'CG_Comb':>10} {'CG_Seq':>10} {'CG_Macro':>12} {'Base_Total':>12} {'Delta':>10}")
    for label, hier in TARGETS:
        ca = cg_area.get(hier, (0, 0, 0, 0, 0))
        ba = base_area.get(hier, (0, 0, 0, 0, 0))
        print(f"{label:<20} {ca[0]:12.1f} {ca[2]:10.1f} {ca[3]:10.1f} {ca[4]:12.1f} {ba[0]:12.1f} {ca[0]-ba[0]:+10.1f}")

    for wk in ["decode_TT25", "decode_FF125", "qdma_TT25", "qdma_FF125"]:
        cg_p = parse_power_hier(os.path.join(cg_dir, "power", wk, "power_hier.rpt"))
        base_p = parse_power_hier(os.path.join(base_dir, "power", wk, "power_hier.rpt"))
        print(f"\n=== POWER {wk} (mW) [r17 CG vs r17 Base] ===")
        print(f"{'Module':<20} {'CG_Int':>8} {'CG_Sw':>8} {'CG_Leak':>8} {'CG_Tot':>8} {'CG_%':>6} {'Base_Tot':>9} {'Red_%':>7}")
        for label, hier in TARGETS:
            cp = cg_p.get(hier, (0, 0, 0, 0, 0))
            bp = base_p.get(hier, (0, 0, 0, 0, 0))
            red = ((cp[3] - bp[3]) / bp[3] * 100.0) if bp[3] > 0 else 0.0
            print(f"{label:<20} {cp[0]*1e3:8.3f} {cp[1]*1e3:8.3f} {cp[2]*1e3:8.3f} {cp[3]*1e3:8.3f} {cp[4]:6.1f} {bp[3]*1e3:9.3f} {red:+6.1f}%")


if __name__ == "__main__":
    main()
