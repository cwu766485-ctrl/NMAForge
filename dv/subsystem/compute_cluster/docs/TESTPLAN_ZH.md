# Compute Cluster 独立 UVM 测试计划

DUT：`ai_accel_compute_cluster`（仅 cluster 本身）。环境说明见 [README](../README.md)。

全芯片 cluster 测试（`dv/uvm` 的 `ai_compute_cluster_e2e_test`）通过 `ai_accel_top`
验证同一份 RTL，属于集成层。本环境属于模块层，直接驱动 launch 接口，并由
SPAD 响应模型控制时序和注入错误。这些场景在全芯片中难以构造或无法构造。

## 1. 验证对象

| 接口 | 内容 | 本环境的驱动/检查方式 |
|---|---|---|
| Launch | `core_start`、`launch_*` 字段、`core_abort`、`watchdog_limit` | launch agent 驱动；监视器在 `core_start` 采样 |
| 完成 | `engine_done/error/error_code/result/cycle_count/element_count`（7 路） | 监视器逐引擎采样，scoreboard 比对 |
| 单字 SPAD 口 ×7 | scalar、FP、banked/CNM、Matrix、SFU、Conv、KV | 响应模型：ready、读延迟、保护/奇偶错误 |
| Matrix banked 读 | 16 字节对齐、4 字、可多笔在途、按序返回 | 响应模型 |
| CNM 四通道 | 一次 admission 携带 4 个 lane 地址 | 响应模型，错误随响应返回 |
| Matrix line 写 | 128 bit + 16 bit strobe | 响应模型按 strobe 写入 |

## 2. 检查机制

- **结果检查：** scoreboard 在 launch 时对 SPAD 镜像做快照，调用
  `ai_golden_model_registry`（与全芯片环境共用的精确模型）预测结果。完成时比对
  错误码和每一个预期写入的 SPAD 字。没有精确模型的 opcode 单独统计为 skipped，
  不计入 checked。
- **协议检查：** `ccl_launch_if` 中的 SVA 要求：在没有 abort 的情况下，未被接收的
  请求必须保持 valid，且地址、数据和 strobe 不变，直到被接收。
- **检查器自检：** `ccl_selfcheck_test` 在响应模型中翻转一次结果写入的 1 个 bit，
  scoreboard 必须恰好报告这一处不一致。

## 3. 测试点

状态：**完成** 表示已有测试且回归通过；**计划** 表示尚未实现。

| 编号 | 测试点 | 测试 | 状态 |
|---|---|---|---|
| TP01 | 7 个引擎各自的合法命令（0x10、0x50、0x51、0x21、0x30、0x35、0x16、0x43） | `ccl_smoke_test` | 完成 |
| TP02 | 随机混合命令，多个引擎并发 | `ccl_random_test` | 完成 |
| TP03 | SPAD 反压（ready 30–80%）、读延迟 1–8、单/多 grant | `ccl_stress_test` | 完成 |
| TP04 | 请求在接收前保持稳定（word、banked、line 口） | SVA，所有测试 | 完成 |
| TP05 | 检查器能发现错误结果 | `ccl_selfcheck_test` | 完成 |
| TP06 | 保护错误注入（每类端口），预期 `ERR_PROTECTION`，错误后无写入 | — | 计划 |
| TP07 | 奇偶错误注入（word、banked、CNM），预期 `ERR_PARITY` | — | 计划 |
| TP08 | 随机时刻 abort：引擎报 `ERR_ABORT`，abort 后无写入，之后能正常恢复 | — | 计划 |
| TP09 | watchdog 超时 | — | 计划 |
| TP10 | 运算中途复位，复位后恢复 | — | 计划 |
| TP11 | 其余 opcode：0x11–0x15、0x17、0x20、0x31、0x52、0x53、0x32–0x34、0x36、0x38、0x39、0x44 | — | 计划 |
| TP12 | 参数边界：m/n/k 边界、shift、activation、饱和、bias | — | 计划 |
| TP13 | launch 后修改 launch 字段，引擎应使用 start 时锁存的值 | — | 计划 |
| TP14 | `ENABLE_CNM=0`（ASIC 配置）：0x20/0x21 返回 `ERR_OP`；`ENABLE_MATRIX_B_CACHE=0` 结果不变 | — | 计划 |
| TP15 | 写入账本：除预期目的区外没有任何写入 | — | 计划 |

## 4. 覆盖率目标

- 功能覆盖（`ccl_coverage`）：opcode、引擎、反压/延迟档位、并发度、错误码，以及
  它们的交叉。目标是适用 bin 100%，不适用的 bin 写明原因后排除。
- 代码覆盖（`tb_ccl_top.dut`，line/cond/FSM/branch/toggle）：完成 TP06–TP15 后
  再逐项分析未覆盖项，排除项需写明原因。

## 5. 当前结果

2026-12-07，VCS V-2023.12-SP1，`make regress`：共 12 次运行，包括 smoke、
selfcheck，以及随机和压力测试各 5 个种子，全部通过。

- 随机/压力测试每次 40 个 launch，每次检查 2,682–5,538 个 SPAD 字，0 不一致。
- 压力种子覆盖：ready 40–62%，延迟 1–8 个周期，单/多 grant 两种模式。
- 合并后的覆盖率：
  - 代码覆盖：line 63.3%，cond 52.5%，toggle 66.7%，FSM 20.2%，branch 52.3%。
  - 功能覆盖：58.3%。
- 这只是起点。错误、abort、复位以及其余 opcode 尚未覆盖（TP06–TP15）。
