#!/usr/bin/env python3
"""Software-driven VCS/DPI-C/UVM regressions for NMAForge V1.11."""

from __future__ import annotations

import argparse
import concurrent.futures
import csv
import os
import json
import re
import subprocess
import sys
import time
from pathlib import Path

VCS_HOME = os.environ.get("VCS_HOME", "/opt/Synopsys/vcs/V-2023.12-SP1")
SIM_DIR = Path(__file__).resolve().parents[1] / "sim"
SW_ROOT = Path(__file__).resolve().parents[4] / "sw"
TESTS_C = Path(__file__).resolve().parents[1] / "tests" / "c"
DPI_DIR = Path(__file__).resolve().parents[1] / "dpi"

GATES = [
    ("gate1", 15, 10000),
    ("gate2", 25, 20000),
    ("gate3", 30, 30000),
    ("gate4", 20, 40000),
    ("gate5", 90, 50000),
    ("gate6", 70, 60000),
    ("gate7", 50, 70000),
]


def compile_sim(out_dir: Path, cov: bool, profile: str = "feature_full", long_task: bool = False,
                enable_sfu_gelu_rq: bool = False) -> Path:
    out_dir.mkdir(parents=True, exist_ok=True)
    simv = out_dir / "simv_sw_val"
    csrc = out_dir / "csrc"
    c_srcs = [
        str(SW_ROOT / "driver" / "nma_driver.c"),
        str(SW_ROOT / "golden" / "nma_golden.c"),
        str(SW_ROOT / "hal" / "dpi" / "nma_hal_dpi.c"),
        str(SW_ROOT / "runtime" / "nma_layout.c"),
        str(SW_ROOT / "runtime" / "nma_spad_alloc.c"),
        str(SW_ROOT / "runtime" / "nma_runtime.c"),
        str(SW_ROOT / "operators" / "nma_ops_matrix.c"),
        str(SW_ROOT / "operators" / "nma_ops_fp.c"),
        str(SW_ROOT / "operators" / "nma_ops_cnn.c"),
        str(SW_ROOT / "operators" / "nma_ops_sfu.c"),
        str(SW_ROOT / "operators" / "nma_ops_kv.c"),
        str(SW_ROOT / "operators" / "nma_ops_transformer.c"),
        str(SW_ROOT / "models" / "nma_model_tiny_gpt2.c"),
        str(SW_ROOT / "models" / "nma_model_tiny_vit.c"),
        str(SW_ROOT / "benchmark" / "nma_cpu_baseline.c"),
        str(SW_ROOT / "benchmark" / "nma_benchmark.c"),
        str(DPI_DIR / "nma_sw_dpi_bridge.c"),
        str(TESTS_C / "sw_val_gate1_csr.c"),
        str(TESTS_C / "sw_val_gate2_dma_spad.c"),
        str(TESTS_C / "sw_val_gate3_engines.c"),
        str(TESTS_C / "sw_val_gate4_faults.c"),
        str(TESTS_C / "sw_val_gate5_rand_ops.c"),
        str(TESTS_C / "sw_val_gate6_rand_multi.c"),
        str(TESTS_C / "sw_val_gate7_rand_lifecycle.c"),
        str(TESTS_C / "sw_val_phase4_ops.c"),
        str(TESTS_C / "sw_val_phase6_models.c"),
        str(TESTS_C / "sw_val_phase8.c"),
    ]
    cflags = (
        f"-std=c11 -O2 -Wall -Wextra "
        f"-I{SW_ROOT / 'include'} -I{SW_ROOT / 'hal' / 'dpi'} -I{TESTS_C}"
    )
    config = json.loads((SW_ROOT.parent / "config" / "profiles" / f"{profile}.json").read_text())
    defines = {f"AI_{key}": value for key, value in config["parameters"].items()}
    cmd = [
        f"{VCS_HOME}/bin/vcs",
        "-full64",
        "-sverilog",
        "-ntb_opts", "uvm-1.2",
        "-debug_access+all",
        "-kdb",
        "-timescale=1ns/1ns",
        "+define+VCS",
        *[f"+define+{key}={value}" for key, value in defines.items()],
        f"-Mdir={csrc}",
        "-CFLAGS", cflags,
        "-top", "tb_ai_accel_uvm",
        "-f", str(SIM_DIR / "sw_validation.f"),
        *c_srcs,
        "-o", str(simv),
        "-l", str(out_dir / "compile.log"),
    ]
    if long_task:
        cmd.append("+define+AI_REPRESENTATIVE_LONG_TASK")
    if enable_sfu_gelu_rq:
        cmd.append("+define+AI_ENABLE_SFU_GELU_RQ")
    if cov:
        cmd.extend([
            "-cm", "line+cond+branch+fsm+tgl",
            "-cm_hier", str(Path(__file__).resolve().parents[3] / "uvm" / "sim" / "dut_only_cov.hier"),
            "-cm_dir", str(out_dir / "compile.vdb"),
        ])
    (out_dir / "compile_command.json").write_text(json.dumps(cmd, indent=2))
    env = os.environ.copy()
    env["VCS_HOME"] = VCS_HOME
    subprocess.run(cmd, cwd=SIM_DIR, env=env, check=True)
    return simv


def run_one(simv: Path, out_dir: Path, gate: str, case_id: int, seed: int, cov: bool):
    run_dir = out_dir / f"{gate}_case{case_id}"
    run_dir.mkdir(parents=True, exist_ok=True)
    log = run_dir / "run.log"
    cmd = [
        str(simv),
        "-no_save",
        "+UVM_TESTNAME=nma_sw_validation_test",
        f"+SW_TEST={gate}",
        f"+SW_SEED={seed}",
        f"+SW_CASE={case_id}",
        f"+ntb_random_seed={seed}",
        "-l", str(log),
    ]
    vdb = run_dir / "cov.vdb"
    if cov:
        cmd.extend(["-cm", "line+cond+branch+fsm+tgl", "-cm_dir", str(vdb)])
    res = subprocess.run(cmd, cwd=run_dir, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    (run_dir / "stdout.log").write_text(res.stdout)
    text = (log.read_text(errors="replace") if log.exists() else "") + "\n" + res.stdout
    ok = (
        res.returncode == 0
        and "[SW_VAL_PASS]" in text
        and "** Report counts by severity" in text
        and not re.search(r"UVM_(WARNING|ERROR|FATAL)\s*:\s*[1-9][0-9]*", text)
    )
    counters = {}
    for tag in ("SW_VAL_CHECKER_SUMMARY", "CLUSTER_TASK_LIFECYCLE", "DMA_PREDICTOR_SUMMARY", "PHASE8_PROTOCOL_HITS", "SW_VAL_MATRIX_TELEMETRY"):
        match = re.search(r"\[" + tag + r"\] ([^\n]*)", text)
        if match:
            counters.update({tag + "." + k: int(v) for k, v in re.findall(r"(\w+)=(\d+)", match.group(1)) if k != "err"})
            counters.update({tag + "." + k + "_errors": int(v) for k, v in
                             re.findall(r"(\w+)=\d+\(err=(\d+)\)", match.group(1))})
    if gate == "phase10":
        ok = ok and "[PHASE10_BASELINE]" in res.stdout and res.stdout.count("[PHASE10_LAYER_PASS]") == 4
    if gate == "phase9":
        ok = ok and "[PHASE9_BASELINE]" in res.stdout and res.stdout.count("[PHASE9_LAYER_PASS]") == 4
    if gate == "phase8":
        ok = ok and all(counters.get(key, 0) > 0 for key in (
            "SW_VAL_CHECKER_SUMMARY.axil", "SW_VAL_CHECKER_SUMMARY.launches",
            "SW_VAL_CHECKER_SUMMARY.completions", "CLUSTER_TASK_LIFECYCLE.golden_checks"))
        hit = {0: "arbitration", 1: "abort_ar", 2: "abort_aw", 9: "abort_outstanding"}.get(case_id)
        if case_id >= 100 and case_id % 10 == 0:
            hit = "abort_aw" if (case_id // 10) % 2 else "abort_ar"
        if case_id >= 100 and case_id % 10 == 1:
            hit = "arbitration"
        if hit:
            ok = ok and counters.get(f"PHASE8_PROTOCOL_HITS.{hit}", 0) > 0
    return gate, case_id, ok, str(log), str(vdb), counters


def main() -> int:
    ap = argparse.ArgumentParser()
    profiles=json.loads((SW_ROOT.parent / "config" / "nma_build_config.json").read_text())["profiles"]
    ap.add_argument("--profile", choices=sorted(profiles), default="feature_full")
    ap.add_argument("--long-task", action="store_true", help="Use existing 200000-cycle representative-task assertion bound")
    ap.add_argument("--enable-sfu-gelu-rq", action="store_true", help="Opt-in compile of experimental SFU GELU+Requant fusion (+define+AI_ENABLE_SFU_GELU_RQ); default OFF")
    ap.add_argument("--phase8", action="store_true", help="100 directed and 900 seeded randomized Phase 8 cases")
    ap.add_argument("--cases", nargs="+", help="Explicit test:case:seed triples")
    ap.add_argument("--jobs", type=int, default=8)
    ap.add_argument("--cov", action="store_true")
    ap.add_argument("--out", default="/tmp/nmaforge_v111_sw_regress")
    ap.add_argument("--scale", type=int, default=1, help="1=full 300 runs")
    args = ap.parse_args()

    out_dir = Path(args.out)
    if out_dir.exists():
        ap.error(f"Output path already exists: {out_dir}")

    t0 = time.time()
    print(f"[SW_REGRESS] Compiling simv_sw_val (cov={args.cov}, h1={args.enable_sfu_gelu_rq}) -> {out_dir}")
    simv = compile_sim(out_dir, args.cov, args.profile, args.long_task, args.enable_sfu_gelu_rq)

    jobs = []
    for gate, count, base_seed in GATES:
        n = max(1, count // args.scale)
        for cid in range(n):
            jobs.append((gate, cid, base_seed + cid))

    if args.phase8:
        jobs = [("phase8", cid, 80000 + cid) for cid in range(1000)]
    if args.cases:
        jobs = [(g, int(c), int(s)) for g, c, s in (item.split(":") for item in args.cases)]

    (out_dir / "cases.json").write_text(json.dumps(jobs, indent=2))
    print(f"[SW_REGRESS] Launching {len(jobs)} runs with --jobs {args.jobs}...")
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = [pool.submit(run_one, simv, out_dir, g, c, s, args.cov) for g, c, s in jobs]
        for fut in concurrent.futures.as_completed(futs):
            results.append(fut.result())

    (out_dir / "results.json").write_text(json.dumps(results, indent=2))
    by_gate = {g: [0, 0] for g, _, _ in jobs}
    vdbs = []
    failures = []
    fields = sorted({k for _, _, _, _, _, counters in results for k in counters})
    with (out_dir / "telemetry.csv").open("w", newline="") as fh:
        writer = csv.DictWriter(fh, fieldnames=["test", "case", "seed", "pass"] + fields)
        writer.writeheader()
        seeds = {(g, c): s for g, c, s in jobs}
        for g, cid, ok, _, _, counters in sorted(results):
            writer.writerow({"test": g, "case": cid, "seed": seeds[g, cid], "pass": int(ok), **counters})
    for g, cid, ok, log, vdb, counters in results:
        by_gate[g][1] += 1
        if ok:
            by_gate[g][0] += 1
        else:
            failures.append((g, cid, log))
        if args.cov and Path(vdb).exists():
            vdbs.append(vdb)

    for g in by_gate:
        p, tot = by_gate[g]
        print(f"  {g}: {p}/{tot} PASS")

    total_p = sum(v[0] for v in by_gate.values())
    total_n = sum(v[1] for v in by_gate.values())
    print(f"[SW_REGRESS] TOTAL: {total_p}/{total_n} PASS in {time.time() - t0:.1f}s")

    if failures:
        print("[SW_REGRESS] FAILURES:")
        for g, cid, log in failures[:10]:
            print(f"  {g} case {cid}: {log}")

    if args.cov and vdbs:
        urg_dir = out_dir / "urg_merged"
        urg_cmd = [
            f"{VCS_HOME}/bin/urg",
            "-full64",
            "-dir", str(out_dir / "compile.vdb"),
            *vdbs,
            "-hier", str(Path(__file__).resolve().parents[3] / "uvm" / "sim" / "dut_only_cov.hier"),
            "-format", "text",
            "-report", str(urg_dir),
            "-log", str(out_dir / "urg.log"),
        ]
        subprocess.run(urg_cmd, check=True)
        print(f"[SW_REGRESS] URG merged report -> {urg_dir}")
        for fname in ("dashboard.txt", "groups.txt"):
            fpath = urg_dir / fname
            if fpath.exists():
                print(f"--- {fname} ---")
                print(fpath.read_text(errors="replace"))

    return int(bool(failures))


if __name__ == "__main__":
    sys.exit(main())
