#!/usr/bin/env python3
"""Map parsed requirements to reproducible CCL UVM test commands."""

TP_TEST_MAP = {
    "TP01": "ccl_smoke_test",
    "TP06": "ccl_prot_test",
    "TP07": "ccl_parity_test",
    "TP08": "ccl_abort_test",
    "TP09": "ccl_watchdog_test",
    "TP10": "ccl_reset_test",
    "TP11": "ccl_opcode_test",
    "TP12": "ccl_opcode_test",
    "TP13": "ccl_opcode_test",
    "TP17": "ccl_mixed_test",
    "TP18": "ccl_mixed_test",
    "TP19": "ccl_b2b_test",
    "TP20": "ccl_boundary_test",
    "TP21": "ccl_config_test",
    "TP28": "ccl_prio_test",
    "TP30": "ccl_same_done_test",
    "TP35": "ccl_prio2_test",
    "TP36": "ccl_edge_test",
}


def generate_commands(reqs):
    cmds = []
    seen_tests = set(["ccl_smoke_test", "ccl_selfcheck_test", "ccl_v181_edge_test"])
    for r in reqs:
        t = TP_TEST_MAP.get(r["id"])
        if t:
            seen_tests.add(t)
    for t in sorted(seen_tests):
        cmds.append("make -C dv/subsystem/compute_cluster/sim run TEST=%s" % t)
    cmds.append("make -C dv/subsystem/compute_cluster/sim mutation")
    return cmds
