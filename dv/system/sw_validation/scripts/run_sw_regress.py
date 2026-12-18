#!/usr/bin/env python3
"""Parallel 300-run software-driven verification runner for NMAForge V1.11."""

from __future__ import annotations

import argparse
import concurrent.futures
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

VCS_HOME = "/opt/Synopsys/vcs/V-2023.12-SP1"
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


def compile_sim(out_dir: Path, cov: bool) -> Path:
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
    ]
    cflags = (
        f"-std=c11 -O2 -Wall -Wextra "
        f"-I{SW_ROOT / 'include'} -I{SW_ROOT / 'hal' / 'dpi'} -I{TESTS_C}"
    )
    cmd = [
        f"{VCS_HOME}/bin/vcs",
        "-full64",
        "-sverilog",
        "-ntb_opts", "uvm-1.2",
        "-debug_access+all",
        "-kdb",
        "-timescale=1ns/1ns",
        "+define+VCS",
        "+define+AI_SPAD_WORDS_PER_BANK=32768",
        "+define+AI_ENABLE_CNM=1",
        f"-Mdir={csrc}",
        "-CFLAGS", cflags,
        "-top", "tb_ai_accel_uvm",
        "-f", str(SIM_DIR / "sw_validation.f"),
        *c_srcs,
        "-o", str(simv),
        "-l", str(out_dir / "compile.log"),
    ]
    if cov:
        cmd.extend([
            "-cm", "line+cond+branch+fsm+tgl",
            "-cm_hier", str(Path(__file__).resolve().parents[3] / "uvm" / "sim" / "dut_only_cov.hier"),
            "-cm_dir", str(out_dir / "compile.vdb"),
        ])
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
    text = log.read_text(errors="replace") if log.exists() else res.stdout
    ok = (
        res.returncode == 0
        and "[SW_VAL_PASS]" in text
        and "** Report counts by severity" in text
        and not re.search(r"UVM_(WARNING|ERROR|FATAL)\s*:\s*[1-9][0-9]*", text)
    )
    return gate, case_id, ok, str(log), str(vdb)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--jobs", type=int, default=8)
    ap.add_argument("--cov", action="store_true")
    ap.add_argument("--out", default="/tmp/nmaforge_v111_sw_regress")
    ap.add_argument("--scale", type=int, default=1, help="1=full 300 runs")
    args = ap.parse_args()

    out_dir = Path(args.out)
    if out_dir.exists():
        shutil.rmtree(out_dir)

    t0 = time.time()
    print(f"[SW_REGRESS] Compiling simv_sw_val (cov={args.cov}) -> {out_dir}")
    simv = compile_sim(out_dir, args.cov)

    jobs = []
    for gate, count, base_seed in GATES:
        n = max(1, count // args.scale)
        for cid in range(n):
            jobs.append((gate, cid, base_seed + cid))

    print(f"[SW_REGRESS] Launching {len(jobs)} runs with --jobs {args.jobs}...")
    results = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=args.jobs) as pool:
        futs = [pool.submit(run_one, simv, out_dir, g, c, s, args.cov) for g, c, s in jobs]
        for fut in concurrent.futures.as_completed(futs):
            results.append(fut.result())

    by_gate = {g: [0, 0] for g, _, _ in GATES}
    vdbs = []
    failures = []
    for g, cid, ok, log, vdb in results:
        by_gate[g][1] += 1
        if ok:
            by_gate[g][0] += 1
        else:
            failures.append((g, cid, log))
        if args.cov and Path(vdb).exists():
            vdbs.append(vdb)

    for g, _, _ in GATES:
        p, tot = by_gate[g]
        print(f"  {g}: {p}/{tot} PASS")

    total_p = sum(v[0] for v in by_gate.values())
    total_n = sum(v[1] for v in by_gate.values())
    print(f"[SW_REGRESS] TOTAL: {total_p}/{total_n} PASS in {time.time() - t0:.1f}s")

    if failures:
        print("[SW_REGRESS] FAILURES:")
        for g, cid, log in failures[:10]:
            print(f"  {g} case {cid}: {log}")
        return 1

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

    return 0


if __name__ == "__main__":
    sys.exit(main())
