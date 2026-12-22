import csv
from pathlib import Path
from itertools import product

root = Path("research/v2.1/evidence")
def read(path):
    with (root / path).open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))

rows = read("round4/model_cases.csv")
idx = {(r["variant"], int(r["case_id"])): r for r in rows}
groups = "legacy exact k64 roll roll_k64 k256 auto".split()
assert len(rows) == 28 and set(idx) == set(product(groups, range(6, 10)))
for (v, cid), r in idx.items():
    def n(k):
        return int(r[k])
    assert r["verdict"] == r["status"] == "PASS"
    assert (r["profile"], n("seed"), n("guarded"), n("threshold")) == ("asic_product", 20261218, 1, 256)
    assert r["mode"] == "M%d" % (cid // 2)
    assert r["model"] == ("TinyGPT2", "TinyViT")[cid % 2]
    assert n("total_cycles") == n("observed_cycles")
    assert len({n(k) for k in ("descriptors", "completions", "uvm_launches", "uvm_retired", "uvm_completions")}) == 1
    assert n("uvm_golden_checks") + n("uvm_dma_qdma") == n("uvm_launches")
    assert n("sw_issued_macs") == n("uvm_launch_shape_macs") == n("uvm_retired_shape_macs")
    assert n("sw_useful_macs") + n("padding_macs") == n("sw_issued_macs")
    assert n("dma_read_bytes") == n("axi_dma_read_bus")
    assert n("dma_write_bytes") == n("axi_dma_write_valid")
    assert all(n(k) == 0 for k in ("sw_cpu_macs", "uvm_err_cpls", "uvm_golden_skips", "uvm_unmatched_completions",
        "uvm_dma_load_data_checks_errors", "uvm_dma_store_data_checks_errors", "uvm_dma_spad_addr_checks_errors"))
    if v in ("roll_k64", "k256"):
        print(v, cid, n("total_cycles"), "busy_pct", round(100*n("matrix_busy")/n("total_cycles"), 3),
              "non_matrix_non_qdma", n("descriptors")-n("uvm_matrix_launches")-n("uvm_dma_qdma"))
budget = read("round3/budget_cases.csv")
assert len(budget) == 22 and all(r["verdict"] == "PASS" for r in budget)
assert sum(r["expected"] == "RANGE" for r in budget) == 8
print("history consistency PASS")
