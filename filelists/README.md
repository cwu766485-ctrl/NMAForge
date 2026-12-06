# filelists/ — 统一编译入口

| 文件 | 内容 | 已验证 |
|---|---|---|
| `full_accel.f` | `ai_accel_top` 全部可综合 RTL(不含 SVA/TB) | VCS 编译/展开通过,top=`ai_accel_top` |
| `compute_cluster.f` | `rtl/compute/*` + 调度器 + SPAD mux + cluster fabric | VCS 编译/展开通过,top=`ai_accel_compute_cluster` |
| `matrix.f` | Matrix 引擎 3 个文件 | VCS 编译/展开通过,top=`ai_tensor_matrix_core` |

用法:**在仓库根目录**运行,路径均相对仓库根。例:

    vcs -full64 -sverilog +define+VCS -f filelists/full_accel.f -top ai_accel_top

`full_accel.f` 由 `dv/subsystem/top_smoke/sim/ai_accel.f` 派生,现有 DV、SpyGlass、FPGA 列表**未改动**仍是各自流程的权威来源。新增/移动 RTL 时需同步本目录。
