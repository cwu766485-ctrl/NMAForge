#!/usr/bin/env python3
"""Replay the two new seed/guard combinations using the audited focus builds."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import importlib.util
import json
from pathlib import Path
import subprocess
import sys

import audit_round2 as audit

ARMS = ("exact", "k64", "roll", "roll_k64")
audit.HASH["roll_k64"] = "dec25ca46eee79b004a8caf79884fa7f82dfbe0f4b161788914599ad6f569668"
CASES = [("phase10", case, 20261219 if case < 20 else 20261220)
         for case in (16, 17, 18, 19, 26, 27, 28, 29)]


def load_runner(snapshot):
    path = snapshot / "dv/system/sw_validation/scripts/run_sw_regress.py"
    spec = importlib.util.spec_from_file_location("sw_runner", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("round2_history", type=Path)
    parser.add_argument("combo_history", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--jobs", type=int, default=4)
    args = parser.parse_args()
    out = args.out.resolve()
    out.mkdir(exist_ok=False, parents=True)
    jobs = {}
    results = {arm: [] for arm in ARMS}
    builds = {}
    for arm in ARMS:
        root = (args.combo_history if arm == "roll_k64" else args.round2_history).resolve()
        info = audit.arm_info(root, arm)
        for case in audit.IDS:
            audit.case_info(root, arm, case, *info)
        build = root / arm
        snapshot = build / "snapshot"
        runner = load_runner(snapshot)
        simv = build / "vcs/simv_sw_val"
        if not simv.is_file():
            raise FileNotFoundError(simv)
        dest = out / arm
        dest.mkdir()
        (dest / "cases.json").write_text(json.dumps(CASES, indent=2) + "\n")
        (dest / "build.json").write_text(json.dumps(dict(build=str(build), matrix_sha256=audit.HASH[arm],
            compile_command=audit.readj(build / "vcs/compile_command.json")), indent=2) + "\n")
        builds[arm] = snapshot, runner, simv, dest
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for arm in ARMS:
            snapshot, runner, simv, dest = builds[arm]
            for gate, case, seed in CASES:
                jobs[pool.submit(runner.run_one, simv, dest, gate, case, seed, False)] = arm
        for future in as_completed(jobs):
            arm = jobs[future]
            result = future.result()
            results[arm].append(result)
            dest = builds[arm][3]
            (dest / "results.json").write_text(json.dumps(results[arm], indent=2) + "\n")
            print(f"{arm} case {result[1]}: {'PASS' if result[2] else 'FAIL'}", flush=True)
    for arm, (snapshot, _, _, dest) in builds.items():
        subprocess.run([sys.executable, str(snapshot / "sw/tools/collect_runtime_ablation.py"),
                        "--run", f"asic_product:{dest}", "--baseline",
                        str(snapshot / "docs/benchmark/V1_11_PERFORMANCE_BASELINE.csv"),
                        "--out", str(dest / "tables")], check=True)
    return int(any(not result[2] for row in results.values() for result in row))


if __name__ == "__main__":
    raise SystemExit(main())
