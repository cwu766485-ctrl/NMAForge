#!/usr/bin/env python3
"""Parallel V1.9 GLS regression runner (quick / full300) with unlimited RTL trace cross-check."""

import argparse
import concurrent.futures
import json
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Set, Tuple

from compare_trace import compare_pair, parse_trace


def build_suite(profile: str) -> List[Tuple[str, str, int]]:
    """Return list of (gate, test_name, seed)."""
    jobs: List[Tuple[str, str, int]] = []
    if profile == "quick":
        plan = [
            ("Gate1", "g1_reset_csr", 1),
            ("Gate1", "g1_spad_dma", 1),
            ("Gate1", "g1_xz_sram_init", 1),
            ("Gate2", "g2_scalar_int8", 1),
            ("Gate2", "g2_matrix_array", 1),
            ("Gate2", "g2_fpu_fp16_bf16", 1),
            ("Gate2", "g2_sfu", 1),
            ("Gate2", "g2_cnn", 1),
            ("Gate2", "g2_kv_cache", 1),
            ("Gate3", "g3_icg_lifecycle", 1),
            ("Gate4", "g4_e2e_dma_backpressure", 1),
            ("Gate4", "g4_multi_engine_bank_conflict", 1),
            ("Gate4", "g4_mid_compute_reset", 1),
            ("Gate4", "g4_gpt2_vision_subgraphs", 1),
            ("Gate5", "g5_random_mixed", 3),
            ("Gate5", "g5_random_reset_fault", 2),
        ]
    elif profile == "full300":
        plan = [
            # Gate 1: 30 runs (10%)
            ("Gate1", "g1_reset_csr", 10),
            ("Gate1", "g1_spad_dma", 10),
            ("Gate1", "g1_xz_sram_init", 10),
            # Gate 2: 60 runs (20%)
            ("Gate2", "g2_scalar_int8", 10),
            ("Gate2", "g2_matrix_array", 10),
            ("Gate2", "g2_fpu_fp16_bf16", 10),
            ("Gate2", "g2_sfu", 10),
            ("Gate2", "g2_cnn", 10),
            ("Gate2", "g2_kv_cache", 10),
            # Gate 3 & Gate 4: 60 runs (20%)
            ("Gate3", "g3_icg_lifecycle", 15),
            ("Gate4", "g4_e2e_dma_backpressure", 12),
            ("Gate4", "g4_multi_engine_bank_conflict", 12),
            ("Gate4", "g4_mid_compute_reset", 11),
            ("Gate4", "g4_gpt2_vision_subgraphs", 10),
            # Gate 5: 150 runs (50%)
            ("Gate5", "g5_random_mixed", 120),
            ("Gate5", "g5_random_reset_fault", 30),
        ]
    else:
        raise ValueError(f"Unknown profile: {profile}")

    for gate, test_name, count in plan:
        for s in range(1, count + 1):
            jobs.append((gate, test_name, s))
    return jobs


def run_one(
    run_sh: Path,
    mode: str,
    gate: str,
    test_name: str,
    seed: int,
    out_dir: Path,
    period: str,
) -> Dict[str, Any]:
    t0 = time.time()
    cmd = [
        str(run_sh),
        "--mode", mode,
        "--test", test_name,
        "--seed", str(seed),
        "--period", period,
        "--out-dir", str(out_dir),
    ]
    res = subprocess.run(
        cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE, universal_newlines=True
    )
    dt = time.time() - t0
    log_path = out_dir / f"{test_name}_s{seed}.log"
    trace_path = out_dir / f"{test_name}_s{seed}.trace"
    icg_stats: Dict[str, Dict[str, int]] = {}
    sram_t0_warns = 0
    sram_gt0_warns = 0
    sim_cycles = 0

    if log_path.exists():
        for line in log_path.read_text(errors="replace").splitlines():
            if "Invalid Wake Up Sequence" in line:
                if "at simulation time 0.0" in line:
                    sram_t0_warns += 1
                else:
                    sram_gt0_warns += 1
            m = re.match(
                r"GLS_ICG_STATS name=(\S+) active=(\d+) sleep=(\d+) "
                r"wake_edges=(\d+) sleep_edges=(\d+) te_high=(\d+) en_xz=(\d+) glitch=(\d+)",
                line.strip(),
            )
            if m:
                icg_stats[m.group(1)] = {
                    "active": int(m.group(2)),
                    "sleep": int(m.group(3)),
                    "wake_edges": int(m.group(4)),
                    "sleep_edges": int(m.group(5)),
                    "te_high": int(m.group(6)),
                    "en_xz": int(m.group(7)),
                    "glitch": int(m.group(8)),
                }
            cm = re.search(r"GLS_PASS .* cycles=(\d+)", line)
            if cm:
                sim_cycles = int(cm.group(1))

    trace_lines = parse_trace(trace_path) if trace_path.exists() else []
    opcodes: Dict[str, int] = {}
    for tl in trace_lines:
        om = re.search(r"\bop=([0-9a-fA-F]+)\b", tl)
        if om:
            op_key = "0x" + om.group(1).lower()
            opcodes[op_key] = opcodes.get(op_key, 0) + 1

    return {
        "mode": mode,
        "gate": gate,
        "test": test_name,
        "seed": seed,
        "passed": (res.returncode == 0),
        "wall_s": round(dt, 3),
        "cycles": sim_cycles,
        "sram_t0_warns": sram_t0_warns,
        "sram_gt0_warns": sram_gt0_warns,
        "icg_stats": icg_stats,
        "trace_path": str(trace_path),
        "trace_count": len(trace_lines),
        "opcodes": opcodes,
        "stderr": res.stderr.strip(),
    }


def main() -> int:
    repo = Path(__file__).resolve().parents[3]
    gls_root = repo / "asic/gls"
    run_sh = gls_root / "scripts/run.sh"

    ap = argparse.ArgumentParser(description="Run V1.9 GLS regression.")
    ap.add_argument("--profile", choices=["quick", "full300"], default="quick")
    ap.add_argument("--mode", choices=["func", "timing"], default="func")
    ap.add_argument("--jobs", type=int, default=8)
    ap.add_argument("--period", default="2.5")
    ap.add_argument("--compare-rtl", action="store_true")
    ap.add_argument(
        "--rtl-max-per-test",
        type=int,
        default=0,
        help="0 = unlimited (compare all runs against RTL reference)",
    )
    args = ap.parse_args()

    suite = build_suite(args.profile)
    gls_out = gls_root / "work" / args.mode / "runs"
    rtl_out = gls_root / "work/rtl/runs"
    gls_out.mkdir(parents=True, exist_ok=True)
    rtl_out.mkdir(parents=True, exist_ok=True)

    t_start = time.time()
    results: List[Dict[str, Any]] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = [
            pool.submit(run_one, run_sh, args.mode, g, t, s, gls_out, args.period)
            for (g, t, s) in suite
        ]
        for fut in concurrent.futures.as_completed(futs):
            r = fut.result()
            results.append(r)
            if not r["passed"]:
                print(
                    f"FAIL [{r['gate']}] {r['test']} seed={r['seed']}: {r['stderr']}",
                    file=sys.stderr,
                )

    results.sort(key=lambda x: (x["gate"], x["test"], x["seed"]))
    total_wall = time.time() - t_start

    # RTL reference trace cross-check (unlimited when rtl-max-per-test == 0)
    rtl_checked_runs = 0
    rtl_compared_txns = 0
    rtl_mismatches = 0
    if args.compare_rtl:
        rtl_tasks: List[Tuple[str, str, int]] = []
        seen_per_test: Dict[str, int] = {}
        for g, t, s in suite:
            cnt = seen_per_test.get(t, 0)
            if args.rtl_max_per_test == 0 or cnt < args.rtl_max_per_test:
                rtl_tasks.append((g, t, s))
                seen_per_test[t] = cnt + 1

        rtl_map: Dict[Tuple[str, int], Dict[str, Any]] = {}
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
            futs = [
                pool.submit(run_one, run_sh, "rtl", g, t, s, rtl_out, args.period)
                for (g, t, s) in rtl_tasks
            ]
            for fut in concurrent.futures.as_completed(futs):
                rr = fut.result()
                rtl_map[(rr["test"], rr["seed"])] = rr

        for r in results:
            key = (r["test"], r["seed"])
            if key in rtl_map:
                rr = rtl_map[key]
                rtl_checked_runs += 1
                if not rr["passed"]:
                    rtl_mismatches += 1
                    continue
                cmp_n, diff_n, _ = compare_pair(
                    Path(rr["trace_path"]), Path(r["trace_path"])
                )
                rtl_compared_txns += cmp_n
                rtl_mismatches += diff_n
                if cmp_n == 0:
                    rtl_mismatches += 1

    # Aggregate statistics
    passed_cnt = sum(1 for r in results if r["passed"])
    failed_cnt = len(results) - passed_cnt
    gate_stats: Dict[str, Dict[str, int]] = {}
    icg_totals: Dict[str, Dict[str, int]] = {}
    opcode_totals: Dict[str, int] = {}
    total_gls_txns = 0
    zero_txn_runs = 0
    total_sram_t0 = 0
    total_sram_gt0 = 0
    unique_pairs: Set[Tuple[str, int]] = set()

    for r in results:
        g = r["gate"]
        gs = gate_stats.setdefault(
            g, {"total": 0, "passed": 0, "failed": 0, "transactions": 0}
        )
        gs["total"] += 1
        gs["passed" if r["passed"] else "failed"] += 1
        gs["transactions"] += r["trace_count"]
        total_gls_txns += r["trace_count"]
        if r["trace_count"] == 0:
            zero_txn_runs += 1
        unique_pairs.add((r["test"], r["seed"]))
        total_sram_t0 += r["sram_t0_warns"]
        total_sram_gt0 += r["sram_gt0_warns"]
        for opk, ocnt in r["opcodes"].items():
            opcode_totals[opk] = opcode_totals.get(opk, 0) + ocnt
        for name, st in r["icg_stats"].items():
            agg = icg_totals.setdefault(
                name,
                {
                    "active": 0, "sleep": 0, "wake_edges": 0,
                    "sleep_edges": 0, "te_high": 0, "en_xz": 0, "glitch": 0,
                },
            )
            for k in agg:
                agg[k] += st[k]

    summary = {
        "profile": args.profile,
        "mode": args.mode,
        "gls_mode_label": "Functional GLS without SDF Annotation",
        "period_ns": float(args.period),
        "total_runs": len(results),
        "passed_runs": passed_cnt,
        "failed_runs": failed_cnt,
        "unique_test_seed_pairs": len(unique_pairs),
        "total_gls_transactions_checked": total_gls_txns,
        "zero_transaction_runs": zero_txn_runs,
        "wall_seconds": round(total_wall, 2),
        "gate_breakdown": gate_stats,
        "coverage_counters": {
            "enabled_compute_engine_count": 6,
            "icg_probe_count": len(icg_totals),
            "tested_opcode_count": len(opcode_totals),
        },
        "tested_opcodes": dict(sorted(opcode_totals.items())),
        "sram_t0_waived_warnings": total_sram_t0,
        "sram_gt0_warnings": total_sram_gt0,
        "icg_monitor_totals": icg_totals,
        "rtl_trace_cross_check": {
            "enabled": args.compare_rtl,
            "rtl_max_per_test": args.rtl_max_per_test,
            "runs_compared": rtl_checked_runs,
            "transactions_compared": rtl_compared_txns,
            "mismatches": rtl_mismatches,
        },
        "status": (
            "PASS"
            if (failed_cnt == 0 and rtl_mismatches == 0 and zero_txn_runs == 0)
            else "FAIL"
        ),
    }

    summary_path = gls_root / "reports/gls_regression_summary.json"
    summary_path.parent.mkdir(parents=True, exist_ok=True)
    summary_path.write_text(json.dumps(summary, indent=2) + "\n")

    print(
        f"NMA_GLS_REGRESS profile={args.profile} mode={args.mode} "
        f"passed={passed_cnt}/{len(results)} gls_txns={total_gls_txns} "
        f"rtl_runs={rtl_checked_runs} rtl_txns={rtl_compared_txns} "
        f"rtl_mismatch={rtl_mismatches} wall_s={total_wall:.2f} status={summary['status']}"
    )
    return 0 if summary["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
