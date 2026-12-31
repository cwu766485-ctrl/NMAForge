#!/usr/bin/env python3
"""Compile and run the Phase 13 Host Mock against prepared RC1b model fixtures."""

import argparse
import os
from pathlib import Path
import shlex
import subprocess
import tempfile

HERE = Path(__file__).resolve().parent
MODES = ("direct", "ln", "ln-sm", "ffn", "attention", "prepack")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture", type=Path, required=True,
                        help="model_fixture.h or its containing RC1b package models directory")
    parser.add_argument("--source-dir", type=Path, default=HERE.parents[2],
                        help="NMAForge source tree (defaults to the script's repository)")
    parser.add_argument("--max-mode", choices=MODES, default="prepack",
                        help="highest mode to run; lower modes run as controls")
    parser.add_argument("--baseline-only", action="store_true",
                        help="omit Phase 13 and check the Phase 12 DIRECT baseline")
    parser.add_argument("--mock-source", type=Path, help="optional alternate mock HAL source")
    parser.add_argument("--cc", default=os.environ.get("CC", "cc"))
    args = parser.parse_args()
    root = args.source_dir.resolve()
    fixture = args.fixture.resolve()
    if fixture.is_dir():
        fixture /= "model_fixture.h"
    if fixture.name != "model_fixture.h" or not fixture.is_file():
        parser.error(f"expected readable model_fixture.h, found {fixture}")
    mock = args.mock_source or root / "sw/hal/mock/nma_hal_mock.c"
    sources = [
        HERE / "test_phase13_mock.c",
        mock,
        root / "sw/driver/nma_driver.c",
        root / "sw/golden/nma_golden.c",
        root / "sw/benchmark/nma_benchmark.c",
    ]
    sources.extend(sorted((root / "sw/runtime").glob("*.c")))
    sources.extend(sorted((root / "sw/models").glob("*.c")))
    replaced_matrix = "nma_ops_matrix.c"
    phase13_sources = ("nma_rows.c", "nma_resident.c")
    sources.extend(path for path in sorted((root / "sw/operators").glob("*.c"))
                   if path.name not in (replaced_matrix, *phase13_sources))
    bench = root / "fpga/xczu15eg/rc1b_bench"
    sources.extend((root / "sw/benchmark/nma_cpu_baseline.c", bench / replaced_matrix))
    flags = ["-std=c11", "-O2", "-Wall", "-Wextra"]
    if args.baseline_only:
        max_mode = 0
    else:
        max_mode = MODES.index(args.max_mode)
        flags.append("-DNMA_PHASE13")
        sources.extend(root / "sw/operators" / source for source in phase13_sources)
    include = (root / "sw/include", root / "sw/hal/mock", root / "sw/baremetal/phase12",
               fixture.parent)
    with tempfile.TemporaryDirectory(prefix="nma-phase13-mock-") as build:
        app = Path(build) / "test_phase13_mock"
        command = [*shlex.split(args.cc), *flags, *(f"-I{path}" for path in include),
                   *sources, "-o", app]
        subprocess.run(command, check=True)
        subprocess.run([app, str(max_mode)], check=True)


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        raise SystemExit(error.returncode) from None
