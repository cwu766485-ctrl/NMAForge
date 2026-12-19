#!/usr/bin/env python3
"""Run the default-model ablation on a selected RTL profile.

Guarded cases use both specified seeds. A third weight/input seed is run
with object-bound checks active and timed guard accesses disabled, to
measure the execution path separately. Every case keeps the numerical
and UVM scoreboards enabled.
"""
import argparse
from pathlib import Path
import subprocess
import sys


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--profile", choices=("asic_product", "fpga_optimized"), required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--jobs", type=int, default=8)
    args = parser.parse_args()
    runner = Path(__file__).with_name("run_sw_regress.py")
    args.out.mkdir(parents=True, exist_ok=False)
    for name, cases in [
        ("guarded", [f"phase10:{i}:{20261218 + i // 10}" for i in range(20)]),
        ("execution", [f"phase10:{20 + i}:20261220" for i in range(10)]),
    ]:
        subprocess.run([sys.executable, str(runner), "--profile", args.profile,
                        "--long-task", "--out", str(args.out / name), "--jobs", str(args.jobs),
                        "--cases", *cases], check=True)


if __name__ == "__main__":
    main()
