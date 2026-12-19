#!/usr/bin/env python3
"""Use one direct-worktree VCS build for Round 3 model budgets and Round 4 replay."""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import subprocess
import sys

from run_round2 import load_runner

GROUPS = {"legacy": 0, "exact": 1, "k64": 2, "roll": 3, "roll_k64": 4, "k256": 5, "auto": 6}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo", type=Path)
    parser.add_argument("build", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--groups", nargs="+", choices=[*GROUPS, "budget"], default=[*GROUPS, "budget"])
    args = parser.parse_args()
    repo, build, out = (value.resolve() for value in (args.repo, args.build, args.out))
    runner = load_runner(repo)
    simv = build / "simv_sw_val"
    command = json.loads((build / "compile_command.json").read_text())
    if str(repo / "sw/operators/nma_ops_matrix.c") not in command:
        raise ValueError("VCS build does not use the integrated worktree source")
    if not simv.is_file():
        raise FileNotFoundError(simv)
    out.mkdir(parents=True, exist_ok=False)
    results = {}
    dests = {}
    jobs = {}
    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for group in args.groups:
            dest = out / group
            dest.mkdir()
            dests[group] = dest
            results[group] = []
            cases = ([("phase21_budget", case, 20261218) for case in range(22)] if group == "budget"
                     else [("phase10", GROUPS[group] * 100 + case, 20261218) for case in (6, 7, 8, 9)])
            (dest / "cases.json").write_text(json.dumps(cases, indent=2) + "\n")
            (dest / "build.json").write_text(json.dumps(dict(build=str(build), compile_command=command), indent=2) + "\n")
            for gate, case, seed in cases:
                jobs[pool.submit(runner.run_one, simv, dest, gate, case, seed, False)] = group
        for future in as_completed(jobs):
            group = jobs[future]
            row = future.result()
            results[group].append(row)
            (dests[group] / "results.json").write_text(json.dumps(results[group], indent=2) + "\n")
            print(f"{group} case {row[1]}: {'PASS' if row[2] else 'FAIL'}", flush=True)
    for group, dest in dests.items():
        if group == "budget":
            continue
        subprocess.run([sys.executable, str(repo / "sw/tools/collect_runtime_ablation.py"),
                        "--run", f"asic_product:{dest}", "--baseline",
                        str(repo / "docs/benchmark/V1_11_PERFORMANCE_BASELINE.csv"),
                        "--out", str(dest / "tables")], check=True)
    return int(any(not result[2] for row in results.values() for result in row))


if __name__ == "__main__":
    raise SystemExit(main())
