#!/usr/bin/env python3
"""Build Phase 13 software in the existing VCS/DPI/UVM model cases."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import signal
import subprocess


def abs_filelist(source, target):
    lines = []
    for raw in source.read_text().splitlines():
        line = raw.strip()
        if line.startswith("+incdir+"):
            paths = line[len("+incdir+"):].split("+")
            line = "+incdir+" + "+".join(str((source.parent / p).resolve()) for p in paths)
        elif line and not line.startswith(("//", "#", "+", "-")):
            line = str((source.parent / line).resolve(strict=True))
        lines.append(line)
    target.write_text("\n".join(lines) + "\n")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--mode", type=int, choices=range(1, 6), required=True)
    ap.add_argument("--profile", default="zu15eg_bringup_128k")
    ap.add_argument("--seed", type=int, default=20261218)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--compile-timeout", type=int, default=900, metavar="SECONDS")
    ap.add_argument("--case-timeout", type=int, default=600, metavar="SECONDS")
    ap.add_argument("--prepare-only", action="store_true",
                    help="Write and validate inputs without checking out a VCS license")
    args = ap.parse_args()

    if min(args.compile_timeout, args.case_timeout) < 1:
        ap.error("Timeouts must be positive")
    repo = Path(__file__).resolve().parents[4]
    vcs_home = Path(os.environ.get("VCS_HOME", "/opt/Synopsys/vcs/V-2023.12-SP1"))
    dv = repo / "dv/system/sw_validation"
    sw = repo / "sw"
    tests_c = dv / "tests/c"
    out = args.out.resolve()
    out.mkdir(parents=True, exist_ok=False)

    abs_filelist(dv / "sim/sw_validation.f", out / "rtl.f")
    models = repo / "sw/models"
    include_dir = repo / "sw/include"
    matrix = repo / "fpga/xczu15eg/rc1b_bench/nma_ops_matrix.c"
    rows = repo / "sw/operators/nma_rows.c"
    c_src = [sw / p for p in (
        "driver/nma_driver.c", "golden/nma_golden.c", "hal/dpi/nma_hal_dpi.c",
        "runtime/nma_layout.c", "runtime/nma_spad_alloc.c", "runtime/nma_runtime.c",
        "operators/nma_ops_fp.c", "operators/nma_ops_cnn.c", "operators/nma_ops_sfu.c",
        "operators/nma_ops_kv.c", "operators/nma_ops_transformer.c",
        "benchmark/nma_cpu_baseline.c", "benchmark/nma_benchmark.c")]
    c_src += [matrix, rows, models / "nma_model_tiny_gpt2.c", models / "nma_model_tiny_vit.c"]
    c_src += [repo / "sw/operators/nma_resident.c"]
    c_src += sorted(tests_c.glob("sw_val_gate*.c"))
    c_src += [tests_c / "sw_val_phase4_ops.c", tests_c / "sw_val_phase8.c",
              dv / "dpi/nma_sw_dpi_bridge.c", tests_c / "sw_val_phase6_models.c"]
    for path in c_src:
        path.resolve(strict=True)

    config = json.loads((repo / "config/profiles" / f"{args.profile}.json").read_text())
    defines = [f"+define+AI_{key}={value}" for key, value in config["parameters"].items()]
    cflags = f"-std=c11 -O2 -Wall -Wextra -DNMA_PHASE13 -DNMA_PHASE13_MODE={args.mode} " + " ".join(
        f"-I{p}" for p in (include_dir, sw / "hal/dpi", tests_c, vcs_home / "include"))
    simv = out / "simv"
    cmd = [str(vcs_home / "bin/vcs"), "-full64", "-sverilog", "-ntb_opts", "uvm-1.2",
           "-debug_access+all", "-kdb", "-timescale=1ns/1ns", "+define+VCS",
           "+define+AI_REPRESENTATIVE_LONG_TASK", *defines, "-Mdir=csrc",
           "-CFLAGS", cflags, "-top", "tb_ai_accel_uvm", "-f", "rtl.f",
           *(str(p) for p in c_src), "-o", str(simv), "-l", "compile.log"]
    inputs = [*c_src, *sorted(include_dir.glob("*.h")), dv / "sim/sw_validation.f",
              repo / "config/profiles" / f"{args.profile}.json"]
    manifest = {"command": cmd, "profile": args.profile, "seed": args.seed, "experiment": args.mode,
                "source_sha256": {str(p): hashlib.sha256(p.read_bytes()).hexdigest() for p in inputs}}
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    if args.prepare_only:
        return 0
    compile_log = out / "compile_stdout.log"
    exit_code = run_logged(cmd, out, compile_log, args.compile_timeout)
    if exit_code:
        license_error = "Failed to obtain license" in compile_log.read_text(errors="replace")
        status = ("COMPILE_TIMEOUT" if exit_code == 124 else
                  "LICENSE_BLOCKED" if license_error else "COMPILE_FAILED")
        write_status(out, status, exit_code, 0)
        print(f"{status} ({exit_code}): {compile_log}", flush=True)
        return exit_code

    results = []
    for case in (6, 7):
        run_dir = out / f"phase10_case{case}"
        run_dir.mkdir()
        log = run_dir / "run.log"
        stdout = run_dir / "stdout.log"
        run_cmd = [str(simv), "-no_save", "+UVM_TESTNAME=nma_sw_validation_test",
                   "+SW_TEST=phase10", f"+SW_SEED={args.seed}", f"+SW_CASE={case}",
                   f"+ntb_random_seed={args.seed}", "-l", str(log)]
        (run_dir / "command.json").write_text(json.dumps(run_cmd, indent=2) + "\n")
        run_exit = run_logged(run_cmd, run_dir, stdout, args.case_timeout)
        output = stdout.read_text(errors="replace")
        combined = output + "\n" + (log.read_text(errors="replace") if log.is_file() else "")
        severity = dict(re.findall(r"^UVM_(WARNING|ERROR|FATAL)\s*:\s*(\d+)", combined, re.M))
        ok = (run_exit == 0 and bool(re.search(r"\[SW_VAL_PASS\]", combined))
              and "** Report counts by severity" in combined
              and all(severity.get(kind) == "0" for kind in ("WARNING", "ERROR", "FATAL"))
              and not re.search(r"^UVM_(WARNING|ERROR|FATAL)\s*:\s*[1-9]\d*", combined, re.M)
              and "[PHASE10_BASELINE]" in output and output.count("[PHASE10_LAYER_PASS]") == 4
              and f"[PHASE13_ROWS_PASS] experiment={args.mode}" in output)
        results.append({"case": case, "pass": ok, "exit": run_exit, "severity": severity,
                        "log": str(log), "stdout": str(stdout)})
        (out / "results.json").write_text(json.dumps(results, indent=2) + "\n")
        print(f"phase10:{case} {'PASS' if ok else 'FAIL'} {stdout}", flush=True)
    passed = all(result["pass"] for result in results)
    write_status(out, "PASS" if passed else "FAIL", 0, len(results))
    return 0 if passed else 1


def run_logged(cmd, cwd, log_path, timeout):
    """Retain partial logs and stop the entire tool process group on timeout."""
    with log_path.open("w") as log:
        try:
            proc = subprocess.Popen(cmd, cwd=cwd, stdout=log, stderr=subprocess.STDOUT,
                                    start_new_session=True)
        except OSError as error:
            print(error, file=log)
            return 127
        try:
            return proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(proc.pid, signal.SIGTERM)
            try:
                proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(proc.pid, signal.SIGKILL)
                proc.wait()
            print(f"Timed out after {timeout} seconds", file=log)
            return 124


def write_status(out, status, compile_exit, cases_run):
    result = {"status": status, "compile_exit": compile_exit, "cases_run": cases_run}
    (out / "status.json").write_text(json.dumps(result, indent=2) + "\n")


if __name__ == "__main__":
    raise SystemExit(main())
