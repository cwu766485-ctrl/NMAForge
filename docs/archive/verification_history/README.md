# Verification run history

Dated run records, replays, audits and closure notes from October and November
2026. Each applies only to the commit it names. None describes the V1.7 RTL.

| Prefix | Content |
|---|---|
| `A10_DV_*` | A10 workstream runs; evidence for the [A10 RTM](../../verification/A10_DV_RTM.md) |
| `COMPUTE_CLUSTER_*` | Compute-cluster runs, numbered `R<n>`; evidence for the [Compute Cluster RTM](../../compute_cluster/COMPUTE_CLUSTER_EXECUTION_RTM_2026-10-27.md) |
| `COMPUTE_ENGINE_*` | Block-level engine validation |
| `NMAFORGE_V*` | V1.2, V1.5 and V2 closure reports |
| `OLD_VS_NEW_SYNTHESIS_AUDIT_2026-11-07.md` | Audit of the pre-V1.7 28 nm synthesis study; superseded by the [TSMC28 synthesis report](../../verification/TSMC28_SYNTHESIS_REPORT.md) |
| `frontend_closeout_2026-11-12/` | Frontend closeout snapshot for checkpoint fc60f95d (RTM, static review, 128 KiB ASIC readiness); its `BLOCKED` ASIC rows were closed by the V1.7.1 and 400 MHz synthesis runs |

Current status is in the [product baseline](../../PRODUCT_BASELINE.md). Do not
edit the results here. Put new dated run records in this directory and link them
from the RTM row they support.
