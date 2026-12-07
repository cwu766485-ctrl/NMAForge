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
- **故障后写入账本：** 响应模型记录每个引擎第一次能看到故障（保护错误、
  奇偶错误或 abort）的时钟沿。如果故障发生后超过 2 个周期，引擎才新发出一个
  写请求，就记为 late write，scoreboard 报错。故障发生时已经在等待的请求允许完成。
- **注入有效性：** 如果注入的故障没有落到目标引擎上（地址没被访问），
  scoreboard 报错，避免“没注入也通过”。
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
| TP06 | 保护错误注入：7 个引擎的读和写，整个窗口或命令中途的 16 字节；Matrix line 写 raw error。预期 `ERR_PROTECTION`（Conv/KV 为 `ERR_SPAD`），故障后不再发起新的结果写入，之后能恢复 | `ccl_prot_test` | 完成 |
| TP07 | 奇偶错误注入：每个引擎的读响应，第一笔或随机若干笔正常读之后（word、banked、CNM）。预期 `ERR_PARITY`（Conv/KV 为 `ERR_SPAD`），故障后不再写，之后能恢复 | `ccl_parity_test` | 完成 |
| TP08 | 1–4 个引擎并发运行时，随机时刻 abort：忙的引擎报 `ERR_ABORT`，abort 后不再发起新的结果写入，之后能恢复 | `ccl_abort_test` | 完成 |
| TP09 | watchdog 超时 | — | 计划 |
| TP10 | 运算中途复位，复位后恢复 | — | 计划 |
| TP11 | 其余 opcode：0x11–0x15、0x17、0x20、0x31、0x52、0x53、0x32–0x34、0x36、0x38、0x39、0x44 | — | 计划 |
| TP12 | 参数边界：m/n/k 边界、shift、activation、饱和、bias | — | 计划 |
| TP13 | launch 后修改 launch 字段，引擎应使用 start 时锁存的值 | — | 计划 |
| TP14 | `ENABLE_CNM=0`（ASIC 配置）：0x20/0x21 返回 `ERR_OP`；`ENABLE_MATRIX_B_CACHE=0` 结果不变 | — | 计划 |
| TP15 | 写入账本：除预期目的区外没有任何写入 | — | 计划 |

### 待确认的 SPEC 问题

**故障后撤销未接收的请求。** SPEC 只允许一种情况：Matrix 在 parity 响应到达
的那一拍撤销一笔尚未被接收的 banked 请求。RTL 实际采用更宽的规则：引擎一旦
检测到故障，就撤销尚未被接收的请求。本环境观察到两种情况：

- Matrix line 写保护错误后进入 `ST_ERROR_DRAIN`，撤销 prefetch banked 读。
- SFU 收到 parity 响应后（`error_pending_r`），撤销保持中的 word 请求。
- FP 引擎在故障后也撤销 word 请求（回归中 cover 计数 4 次）。

由于 `ai_spad_arbiter` 的接收是组合逻辑，未被接收的请求不会留下状态，所以
这种撤销没有功能影响。SVA 把它作为明确的例外：只允许把请求撤销（valid 变低），
并且只在响应模型已经记录该引擎发生故障之后；每次发生都由 `c_*_fault_drop`
cover 计数。需要 owner 决定：把规则写进 SPEC，还是修改 RTL 让它只在
parity 情况下撤销。

## 4. 覆盖率目标

- 功能覆盖（`ccl_coverage`）：opcode、引擎、反压/延迟档位、并发度、错误码，以及
  它们的交叉。目标是适用 bin 100%，不适用的 bin 写明原因后排除。
- 代码覆盖（`tb_ccl_top.dut`，line/cond/FSM/branch/toggle）：完成 TP06–TP15 后
  再逐项分析未覆盖项，排除项需写明原因。

## 5. 当前结果

2026-12-07，VCS V-2023.12-SP1，`make regress`：共 27 次运行，全部通过
（`CCL_REGRESS_PASS runs=27`）。包括 smoke、selfcheck，以及 random、stress、
prot、parity、abort 各 5 个种子。

- 随机/压力测试每次 40 个 launch，0 不一致。压力类测试覆盖 ready 40–62%、
  延迟 1–8 个周期、单/多 grant 两种模式。
- 保护测试每次注入 29 个故障，奇偶测试每次 28 个，错误码全部正确，
  late write 为 0。
- abort 测试 5 个种子共 112 个被 abort 的 launch，全部报 `ERR_ABORT`，
  late write 为 0。abort 后的 smoke 全部通过。
- SVA 0 失败。故障后撤销请求（见上面的 SPEC 问题）：banked 6 次，
  banked parity 4 次，FP word 4 次，SFU word 11 次。
- 合并后的覆盖率（`tb_ccl_top`）：
  - 代码覆盖：line 66.9%，cond 57.0%，toggle 67.0%，FSM 33.6%，branch 55.4%。
  - 功能覆盖：86.7%。
  - 与 TP01–TP05 时相比：line 63.3% → 66.9%，FSM 20.2% → 33.6%，
    功能覆盖 58.3% → 86.7%。
- 下一步：TP09–TP15（watchdog、复位、其余 opcode、参数边界、`ENABLE_CNM=0`）。
