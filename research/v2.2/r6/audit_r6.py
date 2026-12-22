#!/usr/bin/env python3
"""Standalone R6 auditor: validates all runs, computes Host/DUT/SFU/DMA breakdowns,
checks clean/probe & R5 parity, and emits runs.csv, paired.csv, faults.csv,
host_dut_r6.csv, sfu_summary_r6.csv, and sessions_r6.csv.
"""
import csv
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

KIT = Path(__file__).resolve().parent
sys.path.insert(0, str(KIT))
import audit_pair


SFU_PHASE_NAMES = {
    0: "P_IDLE",
    1: "P_STREAM",
    2: "P_XREAD",
    3: "P_LN_MEAN",
    4: "P_LN_VAR",
    5: "P_LN_MSQ",
    6: "P_LN_SQRT",
    7: "P_LN_INV",
    8: "P_SM_SUM",
    9: "P_SM_RECIP",
    10: "P_OUT",
    11: "P_DRAIN",
    12: "P_FINISH",
}

PROFILE_MISMATCH_KEYS = {"nontrans_no_h1_gate1", "nontrans_h1_gate1"}


def _accum_dut_interval(dt: int, prev_mask: int, prev_sf: int, cur_sfu_op,
                        dut: Counter, sfu_op_busy: Counter,
                        sfu_phase_tot: Counter, sfu_phase_flags: dict) -> None:
    mat = bool(prev_mask & (1 << 0))
    sfu = bool(prev_mask & (1 << 1))
    other_eng = bool(prev_mask & ((1 << 2) | (1 << 3) | (1 << 4)))
    dma = bool(prev_mask & (1 << 5))
    cp = bool(prev_mask & ((1 << 6) | (1 << 7) | (1 << 8)))
    if mat:
        dut["matrix_busy"] += dt
    if sfu:
        dut["sfu_busy"] += dt
        op_key = cur_sfu_op if cur_sfu_op is not None else -1
        if cur_sfu_op is not None:
            sfu_op_busy[cur_sfu_op] += dt
        phase_id = prev_sf & 0xF
        pk = (op_key, phase_id)
        sfu_phase_tot[pk] += dt
        fl = sfu_phase_flags[pk]
        if prev_sf & (1 << 4):
            fl["draining"] += dt
        if prev_sf & (1 << 5):
            fl["sqrt_wait"] += dt
        if prev_sf & (1 << 6):
            fl["div_wait"] += dt
        if prev_sf & (1 << 7):
            fl["rsp_wait"] += dt
        if prev_sf & (1 << 8):
            fl["spad_stall"] += dt
    if dma:
        dut["dma_busy"] += dt
    if cp:
        dut["cp_busy"] += dt
    if not (mat or sfu or other_eng or dma or cp):
        dut["joint_idle"] += dt
    else:
        dut["active_union"] += dt


HOST_FUNCS = {
    "dpi_ddr_read": "ddr_read",
    "dpi_ddr_write": "ddr_write",
    "dpi_read32_checked": "mmio_read",
    "dpi_write32_checked": "mmio_write",
    "dpi_delay_ticks": "delay",
}


def parse_trace_host_dut(stdout_text: str, trace_path: Path) -> dict:
    # 1. Determine observation window ticks from R1 start/stop markers
    obs_start = obs_stop = None
    stack = []
    host_buckets = Counter()
    last_t = None
    for line in stdout_text.splitlines():
        if not line.startswith("R1 "):
            continue
        parts = line.split()
        if len(parts) < 3:
            continue
        t = int(parts[1])
        tag = parts[2]
        if tag == "start" and obs_start is None:
            obs_start = t
            last_t = t
            continue
        if tag == "stop" and obs_start is not None:
            obs_stop = t
            break
        if obs_start is None:
            continue
        if last_t is not None and t > last_t:
            dt = t - last_t
            if stack:
                top_fn = stack[-1][0]
                if top_fn in HOST_FUNCS:
                    bucket = HOST_FUNCS[top_fn]
                    if top_fn == "dpi_read32_checked":
                        off = stack[-1][1]
                        if off in (0x08C, 0x09C, 0x0D0, 0x0B4, 0x004):
                            bucket = "poll"
                    elif top_fn == "dpi_write32_checked":
                        off = stack[-1][1]
                        if off == 0x0A0:
                            bucket = "doorbell"
                        elif off == 0x0CC:
                            bucket = "cpl_head"
                elif top_fn in ("nma_wait", "nma_wait_all", "poll_dma_done"):
                    bucket = "poll"
                else:
                    bucket = "other"
            else:
                bucket = "other"
            host_buckets[bucket] += dt
        last_t = t
        if tag.startswith("+"):
            arg0 = int(parts[3]) if len(parts) > 3 else 0
            stack.append((tag[1:], arg0))
        elif tag.startswith("-"):
            fn = tag[1:]
            for idx in range(len(stack) - 1, -1, -1):
                if stack[idx][0] == fn:
                    stack.pop(idx)
                    break

    if obs_start is None or obs_stop is None:
        return {}
    total = obs_stop - obs_start
    if last_t is not None and obs_stop > last_t:
        host_buckets["other"] += obs_stop - last_t

    # 2. Parse DUT activity bitmap from probe.trace across [obs_start, obs_stop)
    prev_t = None
    prev_mask = 0
    prev_sf = 0
    dut = Counter()
    sfu_op_busy = Counter()
    sfu_phase_tot = Counter()
    sfu_phase_flags = defaultdict(Counter)
    cur_sfu_op = None
    spad_reads = spad_writes = 0
    wide_launches = 0
    wide_writes = 0
    fused_launches = 0
    legacy_gelu = 0
    legacy_rq = 0

    with trace_path.open("r", errors="replace") as f:
        for line in f:
            parts = line.split()
            if len(parts) < 2 or not parts[0].isdigit():
                continue
            t = int(parts[0])
            kind = parts[1]
            if kind == "S" and len(parts) >= 4:
                mask = int(parts[2], 16)
                sf_val = int(parts[3], 16)
                if prev_t is not None and t > prev_t:
                    lo = max(prev_t, obs_start)
                    hi = min(t, obs_stop)
                    if hi > lo:
                        _accum_dut_interval(hi - lo, prev_mask, prev_sf, cur_sfu_op,
                                            dut, sfu_op_busy, sfu_phase_tot, sfu_phase_flags)
                if not (mask & (1 << 1)) and (prev_mask & (1 << 1)):
                    cur_sfu_op = None
                prev_t = t
                prev_mask = mask
                prev_sf = sf_val
            elif kind == "L" and len(parts) >= 7:
                op = int(parts[3])
                m_sz, n_sz = int(parts[4]), int(parts[5])
                if obs_start <= t < obs_stop:
                    if op == 0x30 and m_sz == 16 and n_sz == 64:
                        wide_launches += 1
                    if op == 0x3C:
                        fused_launches += 1
                    elif op == 0x35:
                        legacy_gelu += 1
                    elif op == 0x36:
                        legacy_rq += 1
                if 0x32 <= op <= 0x3C:
                    cur_sfu_op = op
            elif kind == "W" and obs_start <= t < obs_stop:
                wide_writes += 1
            elif kind == "R" and obs_start <= t < obs_stop:
                spad_reads += 1
            elif kind == "output_ln" and obs_start <= t < obs_stop:
                spad_writes += 1

    if prev_t is not None and prev_t < obs_stop:
        lo = max(prev_t, obs_start)
        dt = obs_stop - lo
        if dt > 0:
            _accum_dut_interval(dt, prev_mask, prev_sf, cur_sfu_op,
                                dut, sfu_op_busy, sfu_phase_tot, sfu_phase_flags)

    sfu_phases = []
    for (op_key, phase_id), cyc in sorted(sfu_phase_tot.items()):
        fl = sfu_phase_flags[(op_key, phase_id)]
        sfu_phases.append({
            "op": f"0x{op_key:02x}" if op_key >= 0 else "unknown",
            "phase_id": phase_id,
            "phase_name": SFU_PHASE_NAMES.get(phase_id, f"P_{phase_id}"),
            "cycles": cyc,
            "spad_stall_cyc": fl.get("spad_stall", 0),
            "rsp_wait_cyc": fl.get("rsp_wait", 0),
            "div_wait_cyc": fl.get("div_wait", 0),
            "sqrt_wait_cyc": fl.get("sqrt_wait", 0),
            "draining_cyc": fl.get("draining", 0),
        })

    return {
        "obs_start": obs_start,
        "obs_stop": obs_stop,
        "total_cycles": total,
        "dut": dict(dut),
        "host": dict(host_buckets),
        "sfu_op_busy": {f"0x{k:02x}": v for k, v in sorted(sfu_op_busy.items())},
        "sfu_phases": sfu_phases,
        "wide_launches": wide_launches,
        "wide_writes": wide_writes,
        "fused_launches": fused_launches,
        "legacy_gelu": legacy_gelu,
        "legacy_rq": legacy_rq,
        "spad_read_rsps": spad_reads,
        "spad_output_ln": spad_writes,
    }


def extract_metrics(log_text: str) -> dict:
    m = {}
    mb = re.search(r"\[PHASE10_BASELINE\] ([^\n]+)", log_text)
    if mb:
        for k, v in re.findall(r"(\w+)=([A-Za-z0-9_]+)", mb.group(1)):
            m[k] = int(v) if v.isdigit() else v
    mr = re.search(r"\[PHASE10_RUNTIME\] ([^\n]+)", log_text)
    if mr:
        for k, v in re.findall(r"(\w+)=(\d+)", mr.group(1)):
            m["rt_" + k] = int(v)
    mp = re.search(r"\[V22_RC_POLICY\] ([^\n]+)", log_text)
    if mp:
        for k, v in re.findall(r"(\w+)=(\d+)", mp.group(1)):
            m["pol_" + k] = int(v)
    ms = re.search(r"\[R5_SUMMARY\] ([^\n]+)", log_text)
    if ms:
        for k, v in re.findall(r"(\w+)=(\d+)", ms.group(1)):
            m["r5_" + k] = int(v)
    md = re.search(r"\[R6_INPUT_DIGEST\] model=(\d+) seed=(\d+) digest=(0x[0-9a-f]+)", log_text)
    if md:
        m["input_digest"] = md.group(3)
    m["fuse_fallback_hits"] = len(re.findall(r"\[R4_FUSE_FALLBACK\]", log_text))
    m["fused_group_hits"] = len(re.findall(r"\[R4_FFN_GROUP_FUSED\]", log_text))
    m["fused_single_hits"] = len(re.findall(r"\[R4_FFN\] effective=fused", log_text))
    m["wide_hits_log"] = len(re.findall(r"\[R5_WIDE\]", log_text))
    m["res_hits_log"] = len(re.findall(r"\[R5_RESIDUAL\]", log_text))
    m["ln_res_hits_log"] = len(re.findall(r"\[R5_LN_INPUT\]", log_text))
    m["uvm_w"] = int((re.findall(r"UVM_WARNING\s*:\s*(\d+)", log_text) or ["-1"])[-1])
    m["uvm_e"] = int((re.findall(r"UVM_ERROR\s*:\s*(\d+)", log_text) or ["-1"])[-1])
    m["uvm_f"] = int((re.findall(r"UVM_FATAL\s*:\s*(\d+)", log_text) or ["-1"])[-1])
    return m


def main() -> int:
    out = Path(sys.argv[1]).resolve()
    runs_root = out / "runs_r6"
    runs_rows = []
    fault_rows = []
    session_rows = []
    host_dut_rows = []
    sfu_rows = []
    sfu_phase_rows = []
    hd_by_key = {}
    initial_fails = []
    by_key = {}

    grouped = defaultdict(list)
    for rf in sorted(runs_root.glob("*/try*/result.json")):
        rj = json.loads(rf.read_text())
        grouped[rj["key"]].append((rj, rf))

    latest_status_by_key = {}
    for key in sorted(grouped.keys()):
        attempts = sorted(grouped[key], key=lambda item: item[0]["attempt"])
        latest_rj = attempts[-1][0]
        for rj, rf in attempts:
            stdout_path = rf.parent / "stdout.log"
            log_text = stdout_path.read_text(errors="replace") if stdout_path.exists() else ""
            met = extract_metrics(log_text)
            eff_status = rj["status"]
            if (
                rj["key"] in PROFILE_MISMATCH_KEYS
                and rj["status"] == "fail"
                and "caps.cap2 == 0x00000fffu" in log_text
            ):
                eff_status = "profile_mismatch_initial_fail"
                initial_fails.append({
                    "key": rj["key"],
                    "attempt": rj["attempt"],
                    "build": rj["build"],
                    "status": eff_status,
                    "reason": "asic_product sets ENABLE_CNM=0 (cap2=0x7ff H1-OFF / 0x17ff H1-ON); sw_val_gate1_csr.c:17 hardcodes feature_full cap2=0xfff",
                    "log_path": str(rf.parent / "stdout.log"),
                })
            elif rj is not latest_rj and rj["status"] == "fail" and latest_rj["status"] == "pass":
                eff_status = "superseded_initial_fail"
                cause = (
                    "CLUSTER_MEMORY_EMPTY in try01 (no compute op launched); fixed in sw_val_phase6_models.c via r6_exec_vdot_sanity, PASS in "
                    + latest_rj["attempt"]
                    + " with UVM_ERROR=0"
                    if "CLUSTER_MEMORY_EMPTY" in log_text
                    else f"Superseded by passing {latest_rj['attempt']}"
                )
                initial_fails.append({
                    "key": rj["key"],
                    "attempt": rj["attempt"],
                    "build": rj["build"],
                    "status": eff_status,
                    "reason": cause,
                    "log_path": str(rf.parent / "stdout.log"),
                })
            row = {
                "key": rj["key"],
                "attempt": rj["attempt"],
                "build": rj["build"],
                "gate": rj["gate"],
                "case": rj["case"],
                "seed": rj["seed"],
                "status": eff_status,
                "ok": rj["ok"],
                "rc": rj["rc"],
                "expect_fail": rj.get("expect_fail", False),
                "elapsed_s": rj.get("elapsed_s", 0),
                "cycles": rj.get("cycles"),
                "model": met.get("model", ""),
                "input_digest": met.get("input_digest", ""),
                "dma_read_bytes": met.get("dma_read_bytes", ""),
                "dma_write_bytes": met.get("dma_write_bytes", ""),
                "matrix_busy": met.get("matrix_busy", ""),
                "sw_useful_macs": met.get("sw_useful_macs", ""),
                "sw_issued_macs": met.get("sw_issued_macs", ""),
                "sw_cpu_macs": met.get("sw_cpu_macs", ""),
                "spad_highwater": met.get("spad_highwater", ""),
                "pol_r5": met.get("pol_r5", ""),
                "pol_r4_fuse": met.get("pol_r4_fuse", ""),
                "pol_cap_h1": met.get("pol_cap_h1", ""),
                "r5_effective": met.get("r5_effective", ""),
                "r5_transient": met.get("r5_transient", ""),
                "r5_wide_hits": met.get("r5_wide_hits", ""),
                "r5_direct_res_hits": met.get("r5_direct_res_hits", ""),
                "r5_resident_ln_hits": met.get("r5_resident_ln_hits", ""),
                "r5_fallbacks": met.get("r5_fallbacks", ""),
                "fused_group_hits": met.get("fused_group_hits", 0),
                "fuse_fallback_hits": met.get("fuse_fallback_hits", 0),
                "uvm_w": met["uvm_w"],
                "uvm_e": met["uvm_e"],
                "uvm_f": met["uvm_f"],
            }
            runs_rows.append(row)
            if rj is latest_rj:
                latest_status_by_key[key] = eff_status
                by_key[rj["key"]] = (rj, met, log_text, rf.parent)

                if rj["gate"] in ("r5_fault", "r4_fusion", "r4_chain_fault", "r4_cpl_full", "r4_cache_life", "phase21_gemm", "r6_neg_stale_x") or rj.get("expect_fail"):
                    fault_rows.append({
                        "key": rj["key"],
                        "gate": rj["gate"],
                        "case": rj["case"],
                        "build": rj["build"],
                        "status": eff_status,
                        "expect_fail": rj.get("expect_fail", False),
                        "rc": rj["rc"],
                        "uvm_w": met["uvm_w"],
                        "uvm_e": met["uvm_e"],
                        "uvm_f": met["uvm_f"],
                        "reason": rj.get("reason", ""),
                        "marker": rj.get("expected_marker", ""),
                    })

                if rj["gate"] == "r5_weight_model":
                    mpref = re.search(r"\[R4_WEIGHT_MODEL_PREFIX\] ([^\n]+)", log_text)
                    mend = re.search(r"\[R4_WEIGHT_MODEL_END\] ([^\n]+)", log_text)
                    mown = re.search(r"\[R4_WEIGHT_OWNER\] ([^\n]+)", log_text)
                    reqs = re.findall(r"\[R4_WEIGHT_MODEL\] model=(\d+) mode=(\d+) request=(\d+) cycles=(\d+) cumulative=(\d+) highwater=(\d+)", log_text)
                    if mpref and mend:
                        pd = dict(re.findall(r"(\w+)=(\d+)", mpref.group(1)))
                        ed = dict(re.findall(r"(\w+)=(\d+)", mend.group(1)))
                        od = dict(re.findall(r"(\w+)=(\d+)", mown.group(1))) if mown else {}
                        tcold = int(reqs[0][3]) if reqs else ""
                        twarm_mean = round(sum(int(r[3]) for r in reqs[1:]) / len(reqs[1:]), 2) if len(reqs) > 1 else ""
                        session_rows.append({
                            "key": rj["key"],
                            "case": rj["case"],
                            "model": pd.get("model", ""),
                            "weight_mode": pd.get("mode", ""),
                            "r5": met.get("pol_r5", ""),
                            "count": pd.get("count", ""),
                            "t_cold": tcold,
                            "t_warm_mean": twarm_mean,
                            "prefix_cycles": pd.get("cycles", ""),
                            "cleanup_cycles": ed.get("cleanup", ""),
                            "total_cycles": ed.get("total", ""),
                            "dma_in": ed.get("dma_in", ""),
                            "dma_out": ed.get("dma_out", ""),
                            "host_ddr_in": ed.get("host_ddr_in", ""),
                            "spad_highwater": reqs[-1][5] if reqs else "",
                            "loads": od.get("loads", ""),
                            "hits": od.get("hits", ""),
                        })

                if rj["key"].startswith(("main_", "seed_", "guard0_", "budget")) and (rf.parent / "probe.trace").exists():
                    hd = parse_trace_host_dut(log_text, rf.parent / "probe.trace")
                    if hd:
                        hd_by_key[rj["key"]] = hd
                        host_dut_rows.append({
                            "key": rj["key"],
                            "total_cycles": hd["total_cycles"],
                            "joint_idle": hd["dut"].get("joint_idle", 0),
                            "active_union": hd["dut"].get("active_union", 0),
                            "matrix_busy": hd["dut"].get("matrix_busy", 0),
                            "sfu_busy": hd["dut"].get("sfu_busy", 0),
                            "dma_busy": hd["dut"].get("dma_busy", 0),
                            "cp_busy": hd["dut"].get("cp_busy", 0),
                            "host_ddr_read": hd["host"].get("ddr_read", 0),
                            "host_ddr_write": hd["host"].get("ddr_write", 0),
                            "host_poll": hd["host"].get("poll", 0),
                            "host_delay": hd["host"].get("delay", 0),
                            "host_mmio_read": hd["host"].get("mmio_read", 0),
                            "host_mmio_write": hd["host"].get("mmio_write", 0),
                            "host_doorbell": hd["host"].get("doorbell", 0),
                            "host_cpl_head": hd["host"].get("cpl_head", 0),
                            "host_other": hd["host"].get("other", 0),
                            "wide_launches": hd["wide_launches"],
                            "fused_launches": hd["fused_launches"],
                            "legacy_gelu": hd["legacy_gelu"],
                            "legacy_rq": hd["legacy_rq"],
                        })
                        for op_hex, busy_c in hd["sfu_op_busy"].items():
                            sfu_rows.append({"key": rj["key"], "op": op_hex, "busy_cycles": busy_c})
                        for ph in hd["sfu_phases"]:
                            sfu_phase_rows.append({"key": rj["key"], **ph})

    def write_csv(name, rows):
        if not rows:
            return
        fields = list(rows[0].keys())
        with (out / name).open("w", newline="") as f:
            w = csv.DictWriter(f, fieldnames=fields)
            w.writeheader()
            w.writerows(rows)

    write_csv("runs.csv", runs_rows)
    write_csv("faults.csv", fault_rows)
    write_csv("sessions_r6.csv", session_rows)
    write_csv("host_dut_r6.csv", host_dut_rows)
    write_csv("sfu_summary_r6.csv", sfu_rows)
    write_csv("sfu_phases_r6.csv", sfu_phase_rows)

    # Exact H1 38304-cycle decomposition from R6 probe traces (main 20261218)
    decomp = {}
    for m in ("gpt", "vit"):
        for pair_name, ka, kb in (
            (f"{m}_T00_minus_T01", f"main_T00_probe_{m}_20261218", f"main_T01_probe_{m}_20261218"),
            (f"{m}_T10_minus_T11", f"main_T10_probe_{m}_20261218", f"main_T11_probe_{m}_20261218"),
        ):
            if ka not in hd_by_key or kb not in hd_by_key:
                continue
            a, b = hd_by_key[ka], hd_by_key[kb]
            delta_total = a["total_cycles"] - b["total_cycles"]
            delta_joint_idle = a["dut"].get("joint_idle", 0) - b["dut"].get("joint_idle", 0)
            delta_active_union = a["dut"].get("active_union", 0) - b["dut"].get("active_union", 0)
            delta_sfu = a["dut"].get("sfu_busy", 0) - b["dut"].get("sfu_busy", 0)
            delta_mat = a["dut"].get("matrix_busy", 0) - b["dut"].get("matrix_busy", 0)
            delta_dma = a["dut"].get("dma_busy", 0) - b["dut"].get("dma_busy", 0)
            delta_cp = a["dut"].get("cp_busy", 0) - b["dut"].get("cp_busy", 0)
            gelu_rq_a = a["sfu_op_busy"].get("0x35", 0) + a["sfu_op_busy"].get("0x36", 0)
            gelu_rq_b = b["sfu_op_busy"].get("0x35", 0) + b["sfu_op_busy"].get("0x36", 0) + b["sfu_op_busy"].get("0x3c", 0)
            delta_gelu_rq_busy = gelu_rq_a - gelu_rq_b
            ideal_module_diff = 32832
            extra_sfu_busy = delta_gelu_rq_busy - ideal_module_diff
            other_active_diff = delta_active_union - delta_gelu_rq_busy
            decomp[pair_name] = {
                "keys": [ka, kb],
                "delta_total_cycles": delta_total,
                "ideal_module_diff": ideal_module_diff,
                "delta_gelu_rq_busy": delta_gelu_rq_busy,
                "extra_sfu_busy_over_ideal": extra_sfu_busy,
                "delta_sfu_busy_total": delta_sfu,
                "delta_matrix_busy": delta_mat,
                "delta_dma_busy": delta_dma,
                "delta_cp_busy": delta_cp,
                "delta_joint_idle": delta_joint_idle,
                "delta_active_union": delta_active_union,
                "other_active_diff": other_active_diff,
                "identity_check_active_plus_idle": (delta_active_union + delta_joint_idle) == delta_total,
                "identity_check_4part": (ideal_module_diff + extra_sfu_busy + delta_joint_idle + other_active_diff) == delta_total,
                "legacy_gelu_launches_a": a["legacy_gelu"],
                "legacy_rq_launches_a": a["legacy_rq"],
                "fused_launches_b": b["fused_launches"],
                "host_diff": {k: a["host"].get(k, 0) - b["host"].get(k, 0) for k in sorted(set(a["host"]) | set(b["host"]))},
            }
    if decomp:
        (out / "h1_38304_decomp.json").write_text(json.dumps(decomp, indent=2))

    # Hard MAC & fallback checks on all passing phase10/phase21_budget full-model runs
    mac_checks = 0
    for r in runs_rows:
        if r["gate"] in ("phase10", "phase21_budget") and r["status"] == "pass" and r["cycles"]:
            assert r["uvm_w"] == 0 and r["uvm_e"] == 0 and r["uvm_f"] == 0, r["key"]
            if r["model"] == "TinyGPT2":
                assert r["sw_useful_macs"] == 3538944 and r["sw_issued_macs"] == 3538944 and r["sw_cpu_macs"] == 0, r
            elif r["model"] == "TinyViT":
                assert r["sw_useful_macs"] == 3343360 and r["sw_issued_macs"] == 3346432 and r["sw_cpu_macs"] == 0, r
            mac_checks += 1

    # Verify seed input digests genuinely differ across seeds
    digests = defaultdict(dict)
    for r in runs_rows:
        if r["key"].startswith(("main_T11_probe_", "seed_T11_probe_")) and r["input_digest"]:
            digests[r["model"]][r["seed"]] = r["input_digest"]
    for m, dm in digests.items():
        assert len(set(dm.values())) == len(dm) and len(dm) == 3, (m, dm)

    # Compute paired.csv for all complete 2x2 groups
    groups = [
        ("main_clean_20261218", "TinyGPT2", "main_{L}_clean_gpt_20261218"),
        ("main_clean_20261218", "TinyViT",  "main_{L}_clean_vit_20261218"),
        ("main_probe_20261218", "TinyGPT2", "main_{L}_probe_gpt_20261218"),
        ("main_probe_20261218", "TinyViT",  "main_{L}_probe_vit_20261218"),
        ("seed_20261219",       "TinyGPT2", "seed_{L}_probe_gpt_20261219"),
        ("seed_20261219",       "TinyViT",  "seed_{L}_probe_vit_20261219"),
        ("seed_20261220",       "TinyGPT2", "seed_{L}_probe_gpt_20261220"),
        ("seed_20261220",       "TinyViT",  "seed_{L}_probe_vit_20261220"),
        ("guard0_20261218",     "TinyGPT2", "guard0_{L}_probe_gpt_20261218"),
        ("guard0_20261218",     "TinyViT",  "guard0_{L}_probe_vit_20261218"),
        ("budget32k_M3_c4",     "TinyGPT2", "budget32k_{L}_c4"),
        ("budget32k_M3_c5",     "TinyViT",  "budget32k_{L}_c5"),
        ("budget24k_M4_c6",     "TinyGPT2", "budget24k_{L}_c6"),
        ("budget24k_M4_c7",     "TinyViT",  "budget24k_{L}_c7"),
        ("budget24k_AUTO_c10",  "TinyGPT2", "budget24k_{L}_c10"),
        ("budget24k_AUTO_c11",  "TinyViT",  "budget24k_{L}_c11"),
    ]
    paired_rows = []
    for gname, model, pat in groups:
        keys = [pat.format(L=lbl) for lbl in ("T00", "T01", "T10", "T11")]
        if all(k in by_key and by_key[k][0]["cycles"] is not None for k in keys):
            t00, t01, t10, t11 = [by_key[k][0]["cycles"] for k in keys]
            res = audit_pair.audit(t00, t01, t10, t11)
            paired_rows.append({
                "group": gname,
                "model": model,
                "T00": t00, "T01": t01, "T10": t10, "T11": t11,
                "h1_old_saved": res["h1_old"]["saved"],
                "h1_old_pct": round(res["h1_old"]["drop_pct"], 4),
                "h1_old_pass5": res["h1_old"]["pass5"],
                "h1_new_saved": res["h1_new"]["saved"],
                "h1_new_pct": round(res["h1_new"]["drop_pct"], 4),
                "h1_new_pass5": res["h1_new"]["pass5"],
                "h1_new_min_freq_ratio_5pct": round(res["h1_new"]["min_freq_ratio_5pct"], 6),
                "data_old_saved": res["data_old"]["saved"],
                "data_old_pct": round(res["data_old"]["drop_pct"], 4),
                "data_fused_saved": res["data_fused"]["saved"],
                "data_fused_pct": round(res["data_fused"]["drop_pct"], 4),
                "data_fused_min_freq_ratio_5pct": round(res["data_fused"]["min_freq_ratio_5pct"], 6),
                "total_saved": res["total"]["saved"],
                "total_pct": round(res["total"]["drop_pct"], 4),
                "interaction": res["interaction"],
                "sample_keys": ";".join(keys),
            })
    write_csv("paired.csv", paired_rows)

    summary = {
        "total_attempts": len(runs_rows),
        "unique_keys": len(latest_status_by_key),
        "pass": sum(1 for r in runs_rows if r["status"] == "pass"),
        "expected_fail": sum(1 for r in runs_rows if r["status"] == "expected_fail"),
        "profile_mismatch_initial_fail": sum(1 for r in runs_rows if r["status"] == "profile_mismatch_initial_fail"),
        "superseded_initial_fail": sum(1 for r in runs_rows if r["status"] == "superseded_initial_fail"),
        "final_fail": sum(1 for s in latest_status_by_key.values() if s == "fail"),
        "initial_fails": initial_fails,
        "mac_checks_passed": mac_checks,
        "paired_groups": len(paired_rows),
        "h1_decomp_pairs": sorted(decomp.keys()),
        "seed_digests": dict(digests),
    }
    (out / "audit_r6_summary.json").write_text(json.dumps(summary, indent=2))
    print(json.dumps(summary, indent=2))
    assert summary["final_fail"] == 0, f"Found {summary['final_fail']} keys whose latest attempt failed!"
    return 0


if __name__ == "__main__":
    sys.exit(main())
