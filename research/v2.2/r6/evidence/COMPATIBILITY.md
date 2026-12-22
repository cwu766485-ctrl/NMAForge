# NMAForge V2.2 RC1 兼容性矩阵与默认关闭理由

## 1. 软硬件与开关组合实测（`seed=20261218`）

| 场景 | 硬件构建 | 环境变量 / Profile | TinyGPT2 周期 | TinyViT 周期 | 行为说明 |
|---|---|---|---:|---:|---|
| 产品默认 | `hw_no_h1_clean` (`H1=0`) | 全显式 `0` (`SEL_DEFAULT`) | `1,083,312` | `1,067,677` | 与 `PIN` 行为一致 |
| 旧软件 + 新硬件 | `hw_h1_clean` (`H1=1`) | 全显式 `0` (`SEL_DEFAULT`) | `1,083,312` | `1,067,677` | **0 周期偏差**，无副作用 |
| 新软件 + 旧硬件 | `hw_no_h1_clean` (`H1=0`) | `SEL_T11` (`NMA_R4_FUSE=1`) | `579,049` | `570,982` | 每次 GEMM 组打印 `[R4_FUSE_FALLBACK] requested=1 cap=0 reason=hw_cap_absent`，安全退回 `T10` |
| 显式 `FLAG=0` 护栏 | `hw_h1_clean` (`H1=1`) | `SEL_T10` (`NMA_R4_FUSE=0`) | `579,049` | `570,982` | 禁用 H1 融合（`fused_groups=0`） |
| 显式 R3 关闭护栏 | `hw_h1_clean` (`H1=1`) | `NMA_R3_REUSE=0, NMA_R3_EXT=0` | `812,617` | — | 关闭 R3 reuse/ext，无存在性误触发 |
| `NMA_V22_RC=off` | `hw_h1_clean` (`H1=1`) | `NMA_V22_RC=off` | `1,083,312` | — | 等价 `SEL_DEFAULT` |
| `NMA_V22_RC=sw` | `hw_h1_clean` (`H1=1`) | `NMA_V22_RC=sw` | — | `570,982` | 等价 `SEL_T10` |
| `NMA_V22_RC=fused` | `hw_h1_clean` (`H1=1`) | `NMA_V22_RC=fused` | `540,745` | — | 等价 `SEL_T11` |

## 2. 消除 `getenv()` 与 `FLAG=0` 陷阱

- R6 已清除 `$WT/sw/` 下所有 `getenv()` 调用（静态 grep 核验为 `0` 处），所有策略统一经 `nma_operators.h` 中的显式 C setter/getter（`nma_r3_reuse_select`、`nma_r4_fuse_select`、`nma_r5_strategy`、`nma_v22_rc_select`）传递。
- DPI 桥接层 `nma_sw_dpi_bridge.c` 使用严格 `parse_env_bool`（仅接受 `"0"` 或 `"1"`）与 `parse_env_uint_range`，任何非法值直接返回 `rc=98`。

## 3. 已证实的精确相等 `CAP2` 兼容冲突（为何 `AI_ENABLE_SFU_GELU_RQ` 必须默认关闭）

本轮实测发现 **两处既有测试对 `CAP2` 使用了精确相等断言**（而非按位掩码检查）：

1. **`dv/system/sw_validation/tests/c/sw_val_gate1_csr.c:17`**
   - 断言：`caps.cap2 == 0x00000fffu`
   - 现象：`asic_product` 设 `ENABLE_CNM=0`（清除 `CAP2[11]`），因此 `hw_no_h1_clean` 为 `0x000007ff`、`hw_h1_clean` 为 `0x000017ff`，两者均在 `gate1:0` 失败（日志保留为 `profile_mismatch_initial_fail`）。
   - 处置：保持 `sw_val_gate1_csr.c` 原样未改；`rc1_runner.py` 改用 profile 匹配的 `cnm_disabled:0`（H1-OFF / H1-ON 均 PASS）。

2. **`dv/subsystem/top_smoke/tb/tb_ai_accel_smoke.sv`（运行报错第 181 行）**
   - 现象：默认 H1-OFF 下 `top_smoke/default` 的 `ai_smoke` 与 `ai_run AI_RANDOM_CASES=20` 均 **TEST PASS**；启用 `+define+AI_ENABLE_SFU_GELU_RQ` 的 `top_smoke/h1_on` 唯一报错为：
     `350000 ERROR: architectural capabilities expected=4095/00000fff actual=8191/00001fff`
     （其余 1,750+ 项全通过）。
   - 处置：保持 `tb_ai_accel_smoke.sv` 原样未改，保留失败日志作证据；**此发现直接证实 `AI_ENABLE_SFU_GELU_RQ` 在 RC1 必须保持默认关闭**。
