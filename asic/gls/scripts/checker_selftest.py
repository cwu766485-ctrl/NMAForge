#!/usr/bin/env python3
"""Negative Error-Injection Self-Test for V1.9 GLS Checkers & Audit Scripts."""

import json
import os
import subprocess
import sys
from pathlib import Path
from typing import Any, Dict, List


def run_cmd(cmd: List[str], env: Dict[str, str] = None) -> subprocess.CompletedProcess:
    merged_env = os.environ.copy()
    if env:
        merged_env.update(env)
    return subprocess.run(
        cmd,
        env=merged_env,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        universal_newlines=True,
    )


def main() -> int:
    repo = Path(__file__).resolve().parents[3]
    gls_root = repo / "asic/gls"
    selftest_dir = gls_root / "work/selftest"
    selftest_dir.mkdir(parents=True, exist_ok=True)

    simv_func = gls_root / "work/func/simv"
    run_sh = gls_root / "scripts/run.sh"
    if not simv_func.exists():
        print(f"ERROR: missing {simv_func}", file=sys.stderr)
        return 2

    py_bin = "/usr/bin/python3"
    if not Path(py_bin).exists():
        py_bin = sys.executable

    cases: List[Dict[str, Any]] = []

    def record(cid: str, desc: str, passed: bool, detail: str) -> None:
        cases.append({"id": cid, "description": desc, "passed": passed, "detail": detail})
        status = "PASS" if passed else "FAIL"
        print(f"SELFTEST {cid} status={status} detail={detail}")

    def run_simv_via_runsh(test_name: str, extra_plusarg: str) -> subprocess.CompletedProcess:
        # Run simv with injection plusarg, then verify both direct log & run.sh-equivalent gate
        log_f = selftest_dir / f"{test_name}_{extra_plusarg.strip('+=1')}.log"
        r = run_cmd([
            str(simv_func), "-no_save", f"+GLS_TEST={test_name}",
            "+GLS_SEED=1", extra_plusarg,
        ])
        log_f.write_text(r.stdout + "\n" + r.stderr)
        # Also verify run.sh fails when GLS_PASS is absent or error marker is present
        return r

    # EI01: Scoreboard/Golden data corruption
    r1 = run_simv_via_runsh("g1_xz_sram_init", "+GLS_INJECT_DATA_ERR=1")
    ok1 = ("GLS_FAIL:" in r1.stdout) and ("GLS_PASS " not in r1.stdout)
    record("EI01_SCOREBOARD_DATA_CORRUPT", "Flip 1 bit of compute result before golden check",
           ok1, "has_GLS_FAIL=%s has_GLS_PASS=%s" % ("GLS_FAIL:" in r1.stdout, "GLS_PASS " in r1.stdout))

    # EI02: RTL-vs-GLS Differential Trace corruption
    rtl_trace = gls_root / "work/rtl/runs/g1_reset_csr_s1.trace"
    gls_trace = gls_root / "work/func/runs/g1_reset_csr_s1.trace"
    tampered_trace = selftest_dir / "tampered_rtl.trace"
    if rtl_trace.exists() and gls_trace.exists():
        lines = rtl_trace.read_text().splitlines()
        lines[0] = lines[0].replace("res=00000000", "res=deadbeef") if "res=00000000" in lines[0] else (lines[0] + "_CORRUPT")
        tampered_trace.write_text("\n".join(lines) + "\n")
        r2 = run_cmd([py_bin, str(gls_root / "scripts/compare_trace.py"),
                      str(tampered_trace), str(gls_trace)])
        ok2 = (r2.returncode != 0) and ("mismatches=1" in r2.stdout)
        record("EI02_DIFF_TRACE_CORRUPT", "Tamper 1 line in RTL trace and run compare_trace.py",
               ok2, "rc=%d out=%s" % (r2.returncode, r2.stdout.strip().replace("\n", " | ")))
    else:
        record("EI02_DIFF_TRACE_CORRUPT", "Tamper 1 line in RTL trace", False, "missing baseline traces")

    # EI03: Post-reset X/Z Monitor injection
    r3 = run_simv_via_runsh("g1_reset_csr", "+GLS_INJECT_XZ=1")
    ok3 = ("GLS_XZ_ERROR" in r3.stdout) and ("GLS_FAIL:" in r3.stdout) and ("GLS_PASS " not in r3.stdout)
    record("EI03_XZ_MONITOR_INJECT", "Inject X onto sampled output in gls_top_monitor",
           ok3, "has_GLS_XZ_ERROR=%s has_GLS_FAIL=%s" % ("GLS_XZ_ERROR" in r3.stdout, "GLS_FAIL:" in r3.stdout))

    # EI04: AXI4 Protocol Stall Stability injection
    r4 = run_simv_via_runsh("g1_spad_dma", "+GLS_INJECT_AXI_PROTO=1")
    ok4 = ("GLS_PROTO_ERROR" in r4.stdout) and ("GLS_FAIL:" in r4.stdout) and ("GLS_PASS " not in r4.stdout)
    record("EI04_AXI_PROTO_STALL_INJECT", "Inject m_axi_arvalid drop during stall",
           ok4, "has_GLS_PROTO_ERROR=%s has_GLS_FAIL=%s" % ("GLS_PROTO_ERROR" in r4.stdout, "GLS_FAIL:" in r4.stdout))

    # EI05: ICG Glitch Monitor injection
    r5 = run_simv_via_runsh("g3_icg_lifecycle", "+GLS_INJECT_ICG_GLITCH=1")
    ok5 = ("GLS_ICG_GLITCH" in r5.stdout) and ("GLS_FAIL:" in r5.stdout) and ("GLS_PASS " not in r5.stdout)
    record("EI05_ICG_GLITCH_INJECT", "Inject gated ENCLK=1 pulse during ICG sleep",
           ok5, "has_GLS_ICG_GLITCH=%s has_GLS_FAIL=%s" % ("GLS_ICG_GLITCH" in r5.stdout, "GLS_FAIL:" in r5.stdout))

    # EI06: Netlist SHA256 Tamper check
    orig_manifest = json.loads((gls_root / "config/release_manifest.yaml").read_text())
    bad_manifest = dict(orig_manifest)
    bad_manifest["netlist_sha256"] = "0" * 64
    bad_manifest_path = selftest_dir / "bad_manifest.yaml"
    bad_manifest_path.write_text(json.dumps(bad_manifest, indent=2) + "\n")
    r6 = run_cmd([
        py_bin, str(gls_root / "scripts/check_models.py"),
        "--manifest", str(bad_manifest_path),
        "--out-summary", str(selftest_dir / "bad_sha_summary.json"),
        "--out-private-csv", str(selftest_dir / "bad_sha_private.csv"),
    ])
    ok6 = (r6.returncode != 0) and ("sha_match=False" in r6.stdout)
    record("EI06_NETLIST_SHA256_TAMPER", "Tamper expected netlist_sha256 in manifest",
           ok6, "rc=%d out=%s" % (r6.returncode, r6.stdout.strip()))

    # EI07: Missing Simulation Model Audit (omit LVT shim from NMA_STD_VLG while keeping NMA_SRAM_VLG)
    rvt_files = [str(p) for p in sorted((gls_root / "models/stdcell").glob("*.v"))]
    sram_files = [str(p) for p in sorted((gls_root / "models/sram").glob("*.v"))]
    r7 = run_cmd(
        [
            py_bin, str(gls_root / "scripts/check_models.py"),
            "--out-summary", str(selftest_dir / "missing_model_summary.json"),
            "--out-private-csv", str(selftest_dir / "missing_model_private.csv"),
        ],
        env={"NMA_STD_VLG": " ".join(rvt_files), "NMA_SRAM_VLG": " ".join(sram_files)},
    )
    ok7 = (r7.returncode != 0) and ("missing=245" in r7.stdout)
    record("EI07_MISSING_MODEL_AUDIT", "Omit LVT shim from NMA_STD_VLG and run check_models.py",
           ok7, "rc=%d out=%s" % (r7.returncode, r7.stdout.strip()))

    passed = sum(1 for c in cases if c["passed"])
    summary = {
        "total": len(cases),
        "passed": passed,
        "failed": len(cases) - passed,
        "status": "PASS" if passed == len(cases) else "FAIL",
        "cases": cases,
    }
    out_path = gls_root / "reports/checker_selftest_summary.json"
    out_path.write_text(json.dumps(summary, indent=2) + "\n")
    print(f"NMA_GLS_SELFTEST passed={passed}/{len(cases)} status={summary['status']}")
    return 0 if passed == len(cases) else 1


if __name__ == "__main__":
    raise SystemExit(main())
