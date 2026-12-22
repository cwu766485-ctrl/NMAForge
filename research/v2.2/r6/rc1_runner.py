#!/usr/bin/env python3
"""Standalone, resumable, disk-guarded V2.2 R6 RC1 build & simulation runner.

Supports subcommands:
  build       Compile hw_no_h1_clean, hw_h1_clean, hw_h1_probe into $OUT/builds/
  smoke       Compatibility matrix + FLAG=0 + non-Transformer smokes
  main        Core 2x2 matrix (T00, T01, T10, T11) on clean and probe + audit_pair
  regression  Multi-seed, Guard=0, budgets, cold/warm sessions, faults, negatives
  all         build -> smoke -> main -> regression
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

KIT = Path(__file__).resolve().parent
WT = KIT.parents[2]
SIM_SCRIPTS = WT / "dv/system/sw_validation/scripts"
sys.path.insert(0, str(SIM_SCRIPTS))
import run_sw_regress as sw_regress

MIN_FREE_GIB = 10.0
STATE_LOCK = threading.Lock()

# Selector presets (no existence-check getenv ambiguity: always explicit "0" or "1")
SEL_DEFAULT = dict(NMA_R2="0", NMA_R3="0", NMA_R3_REUSE="0", NMA_R3_EXT="0", NMA_R4="0", NMA_R4_FUSE="0", NMA_R5="0")
SEL_R3_A0   = dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="1", NMA_R3_EXT="1", NMA_R4="0", NMA_R4_FUSE="0", NMA_R5="0")
SEL_T00     = dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="1", NMA_R3_EXT="1", NMA_R4="6", NMA_R4_FUSE="0", NMA_R5="0")
SEL_T01     = dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="1", NMA_R3_EXT="1", NMA_R4="6", NMA_R4_FUSE="1", NMA_R5="0")
SEL_T10     = dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="1", NMA_R3_EXT="1", NMA_R4="6", NMA_R4_FUSE="0", NMA_R5="6")
SEL_T11     = dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="1", NMA_R3_EXT="1", NMA_R4="6", NMA_R4_FUSE="1", NMA_R5="6")
SEL_EXT_T00 = dict(NMA_R2="4", NMA_R3="9", NMA_R3_REUSE="0", NMA_R3_EXT="0", NMA_R4="6", NMA_R4_FUSE="0", NMA_R5="0")
SEL_EXT_T01 = dict(NMA_R2="4", NMA_R3="9", NMA_R3_REUSE="0", NMA_R3_EXT="0", NMA_R4="6", NMA_R4_FUSE="1", NMA_R5="0")
SEL_EXT_T10 = dict(NMA_R2="4", NMA_R3="9", NMA_R3_REUSE="0", NMA_R3_EXT="0", NMA_R4="6", NMA_R4_FUSE="0", NMA_R5="6")
SEL_EXT_T11 = dict(NMA_R2="4", NMA_R3="9", NMA_R3_REUSE="0", NMA_R3_EXT="0", NMA_R4="6", NMA_R4_FUSE="1", NMA_R5="6")


def check_disk(path: Path, need_gib: float = MIN_FREE_GIB) -> float:
    usage = shutil.disk_usage(path)
    free_gib = usage.free / (1024 ** 3)
    if free_gib < need_gib:
        raise RuntimeError(f"Low disk space at {path}: {free_gib:.2f} GiB < reserve {need_gib:.2f} GiB")
    return free_gib


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def load_state(out: Path) -> dict:
    sf = out / "state.json"
    if sf.exists():
        return json.loads(sf.read_text())
    return {"builds": {}, "runs": {}}


def save_state(out: Path, state: dict) -> None:
    sf = out / "state.json"
    fd, tmp_name = tempfile.mkstemp(dir=out, prefix=".state_", suffix=".tmp")
    try:
        with os.fdopen(fd, "w") as f:
            json.dump(state, f, indent=2, sort_keys=True)
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_name, sf)
    finally:
        if os.path.exists(tmp_name):
            os.unlink(tmp_name)


def update_run_state(out: Path, key: str, rec: dict) -> None:
    with STATE_LOCK:
        st = load_state(out)
        st["runs"][key] = rec
        save_state(out, st)


def probe_decorate_c(src: str) -> str:
    header = r"""
#include <stdint.h>
#include <stdio.h>
extern void nma_dpi_sv_get_cycles(uint64_t *);
static void r1_mark(const char *name, uintptr_t a, uintptr_t b, uintptr_t c) {
    uint64_t t;
    nma_dpi_sv_get_cycles(&t);
    printf("R1 %llu %s %llu %llu %llu\n", (unsigned long long)t, name,
        (unsigned long long)a, (unsigned long long)b, (unsigned long long)c);
}
static void r1_end(const char **name) { r1_mark(*name, 0, 0, 0); }
"""
    functions = {
        "dpi_read32_checked": "offset",
        "dpi_write32_checked": "offset,val",
        "dpi_delay_ticks": "ticks",
        "dpi_ddr_write": "addr,bytes",
        "dpi_ddr_read": "addr,bytes",
        "submit_batch": "count",
        "nma_wait": "",
        "nma_wait_all": "",
        "poll_dma_done": "",
        "nma_spad_alloc_bytes": "bytes",
        "nma_spad_alloc_release": "mark",
        "nma_rt_stage_to_spad": "spad_addr,bytes,(uintptr_t)src",
        "nma_rt_read_from_spad": "spad_addr,bytes,(uintptr_t)dst",
        "gemm_optimized": "m,n,k",
        "phase21_check_gemm": "k",
        "nma_ln_rows": "rows,len,(uintptr_t)g",
        "nma_ln_rows_requant_i8": "rows,len,(uintptr_t)g",
        "nma_r3_head": "seq,dh,causal",
        "nma_r3_softmax": "rows,cols,causal",
        "nma_r5_projection": "m,n,k",
        "nma_r5_wide": "k,c,(uintptr_t)b",
        "nma_r5_ln": "rows,len,s->valid",
        "nma_r5_residual_spad": "x,c,dst",
        "nma_r5_begin": "rows,dim,ff",
        "nma_r5_end": "s->mode,s->mark,s->end",
    }
    def entry(m):
        name = m[1]
        if name not in functions and not name.startswith("nma_op_"):
            return m[0]
        args = (functions.get(name, "") or "0").split(",")
        args += ["0"] * (3 - len(args))
        return (
            m[0]
            + f'\n    const char *r1_name __attribute__((cleanup(r1_end))) = "-{name}";'
            + f'\n    r1_mark("+{name}",{",".join(args)});'
        )
    data = re.sub(r"(?m)^(?:static )?(?:int|void|nma_status_t) (\w+)\([^;{{}}]*?\)\s*\{", entry, src)
    data = re.sub(r"(uint64_t layer_start = [^;]+;)", r'\1\n        r1_mark("layer",l+1,0,0);', data)
    data = re.sub(r"(rt->layer_ticks\[l\] = [^;]+;)", r'\1\n            r1_mark("layer",5,0,0);', data)
    for word in ("start", "stop"):
        data = re.sub(r"(nma_dpi_sv_obs_" + word + r"\([^;]*\);)", r'\1\n    r1_mark("' + word + r'",0,0,0);', data)
    if "nma_r3_head(rt,qh" in data:
        data = data.replace("            if (nma_r3_strategy()", '            r1_mark("head_start",l,h,0);\n            if (nma_r3_strategy()')
        data = re.sub(r"((?:scatter_head_ctx|vit_scatter_head)\(ctx_h, concat_i8, [^;]+;)", r'\1\n            r1_mark("head_end",l,h,0);', data, count=1)
    if data == src:
        return src
    return (header if "cleanup(r1_end)" in data else header.split("static void r1_end")[0]) + data


def compute_build_fingerprint(enable_h1: bool, probe: bool) -> str:
    h = hashlib.sha256()
    h.update(f"h1={int(enable_h1)} probe={int(probe)} profile=asic_product long_task=1\n".encode())
    for sub in ("rtl", "sw", "dv/system/sw_validation", "dv/uvm", "config"):
        base = WT / sub
        if not base.exists():
            continue
        for p in sorted(base.rglob("*")):
            if p.is_file() and p.suffix in (".v", ".sv", ".svh", ".c", ".h", ".f", ".json"):
                h.update(str(p.relative_to(WT)).encode())
                h.update(sha256_file(p).encode())
    if probe:
        h.update(sha256_file(KIT / "probe_r6.svh").encode())
    return h.hexdigest()


def build_sim(out: Path, name: str, enable_h1: bool, probe: bool) -> Path:
    check_disk(out, MIN_FREE_GIB)
    bdir = out / "builds" / name
    fp = compute_build_fingerprint(enable_h1, probe)
    st = load_state(out)
    existing = st["builds"].get(name)
    simv = bdir / "simv_sw_val"
    if existing and existing.get("fingerprint") == fp and existing.get("status") == "pass" and simv.exists():
        print(f"[BUILD_SKIP] {name} fingerprint={fp[:12]}", flush=True)
        return simv
    if bdir.exists():
        shutil.rmtree(bdir)
    bdir.mkdir(parents=True, exist_ok=True)
    if probe:
        overlay = bdir / "overlay"
        overlay.mkdir()
        sim = sw_regress.SIM_DIR
        tb = sim.parent / "env/tb_nma_sw_validation.sv"
        newtb = overlay / tb.name
        newtb.write_text(tb.read_text().replace("endmodule", (KIT / "probe_r6.svh").read_text() + "\nendmodule"))
        fl = sim / "sw_validation.f"
        newfl = overlay / fl.name
        newfl.write_text(fl.read_text().replace("../env/" + tb.name, str(newtb)))
        orig_run = sw_regress.subprocess.run
        def launch(cmd, **kwargs):
            cmd = list(cmd)
            cmd[cmd.index("-f") + 1] = str(newfl)
            for i, item in enumerate(cmd):
                if item.endswith(".c"):
                    p = Path(item)
                    body = probe_decorate_c(p.read_text())
                    if body != p.read_text():
                        t = overlay / p.name
                        t.write_text(body)
                        cmd[i] = str(t)
            (bdir / "compile_command.json").write_text(json.dumps(cmd, indent=2))
            return orig_run(cmd, **kwargs)
        from unittest.mock import patch
        with patch.object(sw_regress.subprocess, "run", launch):
            simv = sw_regress.compile_sim(bdir, False, "asic_product", True, enable_h1)
    else:
        simv = sw_regress.compile_sim(bdir, False, "asic_product", True, enable_h1)
    with STATE_LOCK:
        st = load_state(out)
        st["builds"][name] = {"fingerprint": fp, "status": "pass", "simv": str(simv), "h1": enable_h1, "probe": probe}
        save_state(out, st)
    print(f"[BUILD_PASS] {name} fingerprint={fp[:12]}", flush=True)
    return simv


def check_log_ok(gate: str, log: str, rc: int, expect_fail: bool = False) -> tuple[bool, str]:
    if expect_fail:
        return (rc == 0 and "SW_VAL_FAIL" in log), "expected_negative"
    if rc != 0:
        return False, f"rc={rc}"
    if "[SW_VAL_PASS]" not in log or "[SW_VAL_CHECKER_SUMMARY]" not in log:
        return False, "missing_sw_val_pass"
    for sev in ("WARNING", "ERROR", "FATAL"):
        hits = re.findall(r"UVM_" + sev + r"\s*:\s*(\d+)", log)
        if hits != ["0"]:
            return False, f"uvm_{sev.lower()}={hits}"
    if gate in ("phase10", "phase21_budget"):
        if "[V21_BUDGET_REJECT]" in log:
            return True, "budget_reject"
        if log.count("[PHASE10_LAYER_PASS]") != 4:
            return False, "missing_layer_pass"
    elif gate == "phase21_gemm":
        if "[V21_BOUNDARY_PASS]" not in log and "[V21_RECOVERY_PASS]" not in log:
            return False, "missing_v21_pass"
    elif gate.startswith("r4_") or gate.startswith("r5_") or gate == "r6_budget_boundary":
        if "[R4_DIRECT_PASS]" not in log:
            return False, "missing_direct_pass"
    elif gate == "r6_neg_stale_x":
        if "[R6_NEG_REJECTED]" not in log:
            return False, "missing_neg_rejected"
    return True, "ok"


def run_case(out: Path, key: str, build_name: str, gate: str, case_id: int, seed: int,
             sel: dict, expect_fail: bool = False, extra_args: tuple[str, ...] = (),
             expected_marker: str = "") -> dict:
    st = load_state(out)
    binfo = st["builds"][build_name]
    fp = binfo["fingerprint"]
    prev = st["runs"].get(key)
    if prev and prev.get("status") in ("pass", "expected_fail") and prev.get("build_fp") == fp:
        rf = Path(prev["result_path"])
        if rf.exists():
            print(f"[SKIP] {key} (cached {prev['status']})", flush=True)
            return json.loads(rf.read_text())

    check_disk(out, MIN_FREE_GIB)
    folder = out / "runs_r6" / key
    folder.mkdir(parents=True, exist_ok=True)
    attempt = f"try{len(list(folder.glob('try*'))) + 1:02d}"
    p = folder / attempt
    p.mkdir()
    simv = Path(binfo["simv"])
    env = {k: v for k, v in os.environ.items() if not k.startswith("NMA_R") and k != "NMA_V22_RC"}
    env.update(sel)
    cmd = [
        str(simv), "-no_save",
        "+UVM_TESTNAME=nma_sw_validation_test",
        f"+SW_TEST={gate}",
        f"+SW_CASE={case_id}",
        f"+SW_SEED={seed}",
        f"+ntb_random_seed={seed}",
        "-l", str(p / "run.log"),
        *extra_args,
    ]
    if binfo["probe"]:
        cmd.append("+R5_TRACE")
    cmd_rec = dict(key=key, attempt=attempt, build=build_name, build_fp=fp, gate=gate,
                   case=case_id, seed=seed, sel=sel, expect_fail=expect_fail,
                   expected_marker=expected_marker, argv=cmd)
    (p / "command.json").write_text(json.dumps(cmd_rec, indent=2))
    update_run_state(out, key, dict(status="running", attempt_id=attempt, build_fp=fp, rc=None))
    t0 = time.time()
    with (p / "stdout.log").open("w") as f:
        proc = subprocess.run(cmd, cwd=p, env=env, stdout=f, stderr=subprocess.STDOUT)
    elapsed = time.time() - t0
    log_text = (p / "stdout.log").read_text(errors="replace")
    ok, reason = check_log_ok(gate, log_text, proc.returncode, expect_fail=expect_fail)
    if expect_fail and expected_marker:
        ok = ok and (expected_marker in log_text)
    m_cyc = re.search(r"\[PHASE10_BASELINE\].*?total_cycles=(\d+)", log_text)
    cycles = int(m_cyc.group(1)) if m_cyc else None
    m_dig = re.search(r"\[R6_INPUT_DIGEST\] model=(\d+) seed=(\d+) digest=(0x[0-9a-f]+)", log_text)
    digest = m_dig.group(3) if m_dig else None
    res_status = ("expected_fail" if expect_fail else "pass") if ok else "fail"
    res = dict(
        **cmd_rec,
        status=res_status,
        ok=bool(ok),
        reason=reason,
        rc=proc.returncode,
        elapsed_s=round(elapsed, 2),
        cycles=cycles,
        input_digest=digest,
        stdout_sha256=sha256_file(p / "stdout.log"),
        result_path=str(p / "result.json"),
    )
    (p / "result.json").write_text(json.dumps(res, indent=2))
    update_run_state(out, key, dict(
        status=res_status, attempt_id=attempt, build_fp=fp, rc=proc.returncode,
        cycles=cycles, input_digest=digest, reason=reason,
        result_path=str(p / "result.json"), stdout_sha256=res["stdout_sha256"],
    ))
    print(f"[{res_status.upper()}] {key} ({attempt}) rc={proc.returncode} cycles={cycles} {elapsed:.1f}s", flush=True)
    return res


def run_batch(out: Path, specs: list[tuple], jobs: int = 2) -> list[dict]:
    with (out / "expected_r6.jsonl").open("a") as f:
        for s in specs:
            f.write(json.dumps({"key": s[0], "build": s[1], "gate": s[2], "case": s[3], "seed": s[4], "expect_fail": len(s) > 6 and bool(s[6])}) + "\n")
    with ThreadPoolExecutor(max_workers=jobs) as pool:
        return list(pool.map(lambda s: run_case(out, *s), specs))


def stage_build(out: Path, builds: list[str] | None = None) -> None:
    targets = [
        ("hw_no_h1_clean", False, False),
        ("hw_h1_clean", True, False),
        ("hw_h1_probe", True, True),
    ]
    if builds:
        bset = set(builds)
        targets = [t for t in targets if t[0] in bset]
        assert targets, f"No matching builds for {builds}"
    for name, h1, probe in targets:
        build_sim(out, name, enable_h1=h1, probe=probe)


def stage_smoke(out: Path, only: list[str] | None = None) -> None:
    specs = [
        # Product default on H1-OFF hardware
        ("compat_default_no_h1_gpt", "hw_no_h1_clean", "phase10", 506, 20261218, SEL_DEFAULT),
        ("compat_default_no_h1_vit", "hw_no_h1_clean", "phase10", 507, 20261218, SEL_DEFAULT),
        # Old SW / New HW (must match default with 0-cycle delta)
        ("compat_old_sw_new_hw_gpt", "hw_h1_clean", "phase10", 506, 20261218, SEL_DEFAULT),
        ("compat_old_sw_new_hw_vit", "hw_h1_clean", "phase10", 507, 20261218, SEL_DEFAULT),
        # New SW / Old HW (must fall back cleanly to T10)
        ("compat_new_sw_old_hw_gpt", "hw_no_h1_clean", "phase10", 506, 20261218, SEL_T11),
        ("compat_new_sw_old_hw_vit", "hw_no_h1_clean", "phase10", 507, 20261218, SEL_T11),
        # Explicit FLAG=0 guard on H1-ON hardware (must disable fuse/reuse/ext -> exact A0/T10 check)
        ("compat_flag0_guard_gpt", "hw_h1_clean", "phase10", 506, 20261218, SEL_T10),
        ("compat_flag0_guard_vit", "hw_h1_clean", "phase10", 507, 20261218, SEL_T10),
        ("compat_flag0_r3off_gpt", "hw_h1_clean", "phase10", 506, 20261218,
         dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="0", NMA_R3_EXT="0", NMA_R4="0", NMA_R4_FUSE="0", NMA_R5="0")),
        # R3 A0 anchor on H1-OFF hardware
        ("anchor_r3_a0_gpt", "hw_no_h1_clean", "phase10", 506, 20261218, SEL_R3_A0),
        ("anchor_r3_a0_vit", "hw_no_h1_clean", "phase10", 507, 20261218, SEL_R3_A0),
        # Non-Transformer smokes on both H1-OFF and H1-ON
        # Note: gate1:0 hardcodes feature_full cap2==0xfff; asic_product uses ENABLE_CNM=0,
        # so cnm_disabled:0 is the profile-appropriate CSR/CNM smoke. Preserved gate1:0 logs
        # stay in runs_r6/ as profile_mismatch_initial_fail.
        ("nontrans_no_h1_smoke", "hw_no_h1_clean", "smoke", 0, 20261218, SEL_DEFAULT),
        ("nontrans_no_h1_cnm_disabled", "hw_no_h1_clean", "cnm_disabled", 0, 20261218, SEL_DEFAULT),
        ("nontrans_no_h1_gate2", "hw_no_h1_clean", "gate2", 0, 20000, SEL_DEFAULT),
        ("nontrans_no_h1_gate3", "hw_no_h1_clean", "gate3", 0, 30000, SEL_DEFAULT),
        ("nontrans_no_h1_phase4", "hw_no_h1_clean", "phase4_ops", 0, 20261218, SEL_DEFAULT),
        ("nontrans_no_h1_phase8", "hw_no_h1_clean", "phase8", 0, 80000, SEL_DEFAULT),
        ("nontrans_h1_smoke", "hw_h1_clean", "smoke", 0, 20261218, SEL_DEFAULT),
        ("nontrans_h1_cnm_disabled", "hw_h1_clean", "cnm_disabled", 0, 20261218, SEL_DEFAULT),
        ("nontrans_h1_gate2", "hw_h1_clean", "gate2", 0, 20000, SEL_DEFAULT),
        ("nontrans_h1_gate3", "hw_h1_clean", "gate3", 0, 30000, SEL_DEFAULT),
        ("nontrans_h1_phase4", "hw_h1_clean", "phase4_ops", 0, 20261218, SEL_DEFAULT),
        ("nontrans_h1_phase8", "hw_h1_clean", "phase8", 0, 80000, SEL_DEFAULT),
        # Also verify NMA_V22_RC profile env works identically
        ("rc_profile_fused_gpt", "hw_h1_clean", "phase10", 506, 20261218, dict(NMA_V22_RC="fused")),
        ("rc_profile_sw_vit", "hw_h1_clean", "phase10", 507, 20261218, dict(NMA_V22_RC="sw")),
        ("rc_profile_off_gpt", "hw_h1_clean", "phase10", 506, 20261218, dict(NMA_V22_RC="off")),
    ]
    if only:
        oset = set(only)
        specs = [s for s in specs if s[0] in oset]
        assert specs, f"No smoke specs matched {only}"
    res = run_batch(out, specs, jobs=2)
    assert all(r["ok"] for r in res), [r["key"] for r in res if not r["ok"]]
    if only:
        print(f"[STAGE_SMOKE_FILTERED_PASS] count={len(res)}", flush=True)
        return
    # Check key equivalence invariants immediately
    by_k = {r["key"]: r for r in res}
    assert by_k["compat_default_no_h1_gpt"]["cycles"] == by_k["compat_old_sw_new_hw_gpt"]["cycles"]
    assert by_k["compat_default_no_h1_vit"]["cycles"] == by_k["compat_old_sw_new_hw_vit"]["cycles"]
    assert by_k["compat_default_no_h1_gpt"]["cycles"] == by_k["rc_profile_off_gpt"]["cycles"]
    assert by_k["anchor_r3_a0_gpt"]["cycles"] == 738139
    assert by_k["anchor_r3_a0_vit"]["cycles"] == 724799
    print("[STAGE_SMOKE_PASS]", flush=True)


def stage_main(out: Path, only: list[str] | None = None) -> None:
    cells = [("T00", SEL_T00), ("T01", SEL_T01), ("T10", SEL_T10), ("T11", SEL_T11)]
    specs = []
    for build_name, tag in (("hw_h1_clean", "clean"), ("hw_h1_probe", "probe")):
        for label, sel in cells:
            for cid, m in ((506, "gpt"), (507, "vit")):
                specs.append((f"main_{label}_{tag}_{m}_20261218", build_name, "phase10", cid, 20261218, sel))
    if only:
        oset = set(only)
        specs = [s for s in specs if s[0] in oset]
        assert specs, f"No main specs matched {only}"
    res = run_batch(out, specs, jobs=2)
    assert all(r["ok"] for r in res), [r["key"] for r in res if not r["ok"]]
    expected = {
        "T00": {"gpt": 683823, "vit": 675756},
        "T01": {"gpt": 645519, "vit": 637452},
        "T10": {"gpt": 579049, "vit": 570982},
        "T11": {"gpt": 540745, "vit": 532678},
    }
    if only:
        for r in res:
            parts = r["key"].split("_")
            lbl, m = parts[1], parts[3]
            assert r["cycles"] == expected[lbl][m], (r["key"], r["cycles"], expected[lbl][m])
        print(f"[STAGE_MAIN_FILTERED_PASS] count={len(res)}", flush=True)
        return
    by_k = {r["key"]: r for r in res}
    # Clean/probe 0-cycle invariance and R5 anchor match
    for label, _ in cells:
        for m in ("gpt", "vit"):
            c_clean = by_k[f"main_{label}_clean_{m}_20261218"]["cycles"]
            c_probe = by_k[f"main_{label}_probe_{m}_20261218"]["cycles"]
            assert c_clean == c_probe, (label, m, c_clean, c_probe)
            assert c_clean == expected[label][m], (label, m, c_clean, expected[label][m])
    # Verify exact 2x2 separation with audit_pair.py
    pair_out = {}
    for m in ("gpt", "vit"):
        vals = [str(by_k[f"main_{lbl}_clean_{m}_20261218"]["cycles"]) for lbl in ("T00", "T01", "T10", "T11")]
        p = subprocess.run([sys.executable, str(KIT / "audit_pair.py"), *vals], capture_output=True, text=True, check=True)
        pair_out[m] = json.loads(p.stdout)
    (out / "main_2x2_audit.json").write_text(json.dumps(pair_out, indent=2))
    print("[STAGE_MAIN_PASS]", json.dumps(pair_out), flush=True)


def stage_regression(out: Path, only: list[str] | None = None) -> None:
    cells = [("T00", SEL_T00), ("T01", SEL_T01), ("T10", SEL_T10), ("T11", SEL_T11)]
    ext_cells = [("T00", SEL_EXT_T00), ("T01", SEL_EXT_T01), ("T10", SEL_EXT_T10), ("T11", SEL_EXT_T11)]
    specs = []
    # Multi-seed (20261219, 20261220)
    for seed in (20261219, 20261220):
        for label, sel in cells:
            for cid, m in ((506, "gpt"), (507, "vit")):
                specs.append((f"seed_{label}_probe_{m}_{seed}", "hw_h1_probe", "phase10", cid, seed, sel))
    # Guard=0 (526, 527)
    for label, sel in cells:
        for cid, m in ((526, "gpt"), (527, "vit")):
            specs.append((f"guard0_{label}_probe_{m}_20261218", "hw_h1_probe", "phase10", cid, 20261218, sel))
    # Budgets: 32 KiB M3 (4,5 COMBO) and 24 KiB M4/AUTO (6,7,10,11 EXT)
    for cid in (4, 5):
        for label, sel in cells:
            specs.append((f"budget32k_{label}_c{cid}", "hw_h1_probe", "phase21_budget", cid, 20261218, sel))
    for cid in (6, 7, 10, 11):
        for label, sel in ext_cells:
            specs.append((f"budget24k_{label}_c{cid}", "hw_h1_probe", "phase21_budget", cid, 20261218, sel))
    # Tight capacity budgets from phase21_budget (15,17,19,21)
    for cid in (15, 17, 19, 21):
        specs.append((f"budget_tight_c{cid}", "hw_h1_clean", "phase21_budget", cid, 20261218, SEL_T11))
    # Critical capacity boundaries (exact fit vs exact fit - 16 B)
    for cid in range(8):
        specs.append((f"r6_boundary_c{cid}", "hw_h1_clean", "r6_budget_boundary", cid, 20261218, SEL_T11))
    # Directed wide-N, fault, fusion, chain, CPL, cache_life, phase21_gemm
    for cid in range(8):
        specs.append((f"r5_wide_c{cid}", "hw_h1_probe", "r5_wide", cid, 20261218, SEL_T01))
    for cid in range(6):
        specs.append((f"r5_fault_c{cid}", "hw_h1_probe", "r5_fault", cid, 20261218, SEL_T11))
    for cid in range(9):
        specs.append((f"r4_fusion_h1_c{cid}", "hw_h1_probe", "r4_fusion", cid, 20261218, SEL_T01))
    specs.append(("r4_fusion_noh1_c0", "hw_no_h1_clean", "r4_fusion", 0, 20261218, SEL_T00))
    for cid in (0, 1):
        specs.append((f"r4_chain_fault_c{cid}", "hw_h1_probe", "r4_chain_fault", cid, 20261218, SEL_T01))
        specs.append((f"r4_cache_life_c{cid}", "hw_h1_probe", "r4_cache_life", cid, 20261218, SEL_T01))
    specs.append(("r4_cpl_full_c0", "hw_h1_probe", "r4_cpl_full", 0, 20261218, SEL_T01))
    for cid in (6, 7, 8):
        specs.append((f"phase21_gemm_c{cid}", "hw_h1_probe", "phase21_gemm", cid, 20261218,
                      dict(NMA_R2="4", NMA_R3="7", NMA_R3_REUSE="1", NMA_R3_EXT="1", NMA_R4="6", NMA_R4_FUSE="0", NMA_R5="0")))
    # Cold & warm sessions (N=1: 6..11, N=8: 0..5, version change N=2: 13,14,16,17)
    for label, sel in (("R50", SEL_T01), ("R56", SEL_T11)):
        for cid in list(range(6, 12)) + list(range(6)):
            specs.append((f"session_{label}_c{cid}", "hw_h1_clean", "r5_weight_model", cid, 20261218, sel))
    for cid in (13, 14, 16, 17):
        specs.append((f"session_ver_R56_c{cid}", "hw_h1_clean", "r5_weight_model", cid, 20261218, SEL_T11))
    for label, sel in (("R50", SEL_T01), ("R56", SEL_T11)):
        for cid in (19, 20, 22, 23):
            specs.append((f"warm_probe_{label}_c{cid}", "hw_h1_probe", "r5_weight_model", cid, 20261218, sel))
    # Negative stale X tests (must reject with NMA_ERR_STATE cleanly)
    specs.append(("r6_neg_stale_x_c0", "hw_h1_clean", "r6_neg_stale_x", 0, 20261218, SEL_T11))
    specs.append(("r6_neg_stale_x_c1", "hw_h1_clean", "r6_neg_stale_x", 1, 20261218, SEL_T11))
    # Isolated negative checker tests (expect SW_VAL_FAIL at exact checker)
    specs.append(("neg_wrong_col_c8", "hw_h1_probe", "r5_wide", 8, 20261218, SEL_T01, True, (), "c[i]==ref[i]"))
    specs.append(("neg_wrong_shift_c16", "hw_h1_probe", "r5_wide", 16, 20261218, SEL_T01, True, (), "!memcmp(r,rr,sizeof(r))"))

    if only:
        oset = set(only)
        specs = [s for s in specs if s[0] in oset]
        assert specs, f"No regression specs matched {only}"
    res = run_batch(out, specs, jobs=2)
    failed = [r["key"] for r in res if not r["ok"]]
    assert not failed, f"Regression failures: {failed}"
    print(f"[STAGE_REGRESSION_PASS] total={len(res)}", flush=True)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("stage", choices=("build", "smoke", "main", "regression", "all"))
    ap.add_argument("--out", default=os.environ.get("OUT", ""))
    ap.add_argument("--builds", nargs="*", default=None)
    ap.add_argument("--only", nargs="*", default=None)
    args = ap.parse_args()
    if not args.out:
        ap.error("--out or $OUT is required")
    out = Path(args.out).resolve()
    out.mkdir(parents=True, exist_ok=True)
    if args.stage in ("build", "all"):
        stage_build(out, args.builds)
    if args.stage in ("smoke", "all"):
        stage_smoke(out, args.only)
    if args.stage in ("main", "all"):
        stage_main(out, args.only)
    if args.stage in ("regression", "all"):
        stage_regression(out, args.only)
    return 0


if __name__ == "__main__":
    sys.exit(main())
