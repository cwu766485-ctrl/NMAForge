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
- **写入账本：** 响应模型记录每个引擎自上次 launch 以来写入的每个字节。
  成功完成时，scoreboard 检查每个字节都在预期写入（按 strobe）之内。
- **提前完成：** 响应模型记录每个引擎已接收、还没返回的读。引擎报 done 时
  这个数必须为 0。
- **复位：** SVA `a_reset_quiet` 要求复位期间没有 busy、done 和任何请求。
  复位时 scoreboard 丢弃所有在途 launch；之后如有 done 没有对应 launch 即报错。
- **错误前缀（SPEC §4.2.3）：** 报错的命令，已经落地的写入必须是从输出下标 0 开始的
  连续前缀，且每个字都等于 golden 值。abort 和注入故障两条路径都检查。
- **同周期优先级（SPEC §4.2.2）：** `tb_ccl_top` 里的监视器用各引擎内部的 watchdog
  条件判断 abort 和 watchdog 是否在同一周期第一次成立；成立时，完成码必须符合
  冻结的优先级（scalar/CNM/SFU/Matrix：abort 优先；Conv/KV：watchdog 优先；FP：
  先到的 pending 优先，同周期 abort 优先）。结束时打印 `CCL_PRIO_SUMMARY`。
- **完成字段（REQ-CL-012/028）：** 成功完成时，`result` 和 `element_count` 必须等于
  golden 值；`cycle_count` 非 0，且不大于 bench 时钟上 launch 到 done 的距离。
  GEMM accumulate 的 `result` 按 SPEC 预期累加前的值 `R`（F6，见第 7 节）。
- **检查器自检：** `ccl_selfcheck_test` 在响应模型中翻转一次结果写入的 1 个 bit，
  scoreboard 必须恰好报告这一处不一致。

## 3. 测试策略

以约束随机为主，定向测试为辅：

- **主力：** `ccl_mixed_test`（TP17）。每次运行 150 个 launch，覆盖全部 26 个 opcode，
  参数、地址偏移、并发度和故障类型都随机；同时有一个线程随机切换 SPAD 反压
  档位（TP18）。回归中它跑的种子最多（默认 10 个）。
- **按 feature 提取验证点：** 第 4 节的 Feature → 验证点矩阵逐项列出每个 SPEC
  feature 的边界和异常场景，再看随机测试能否打到；打不到的才写定向测试
  （TP27–TP32）。
- **辅助：** 定向测试只用于随机很难碰到的点：SPAD 地址上界（TP20）、每个引擎的
  非法配置（TP21）、同一引擎背靠背启动（TP19），以及 abort/watchdog/reset 的
  精确时刻（TP08–TP10）。
- 所有测试共用同一套检查（第 2 节），所以随机和定向测试检查的标准一样。

## 4. 测试点

状态：**完成** 表示已有测试且回归通过；**发现问题** 表示测试已实现，失败原因是 RTL 问题（见第 7 节）；**计划** 表示尚未实现。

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
| TP09 | 每个引擎 watchdog 超时报 `ERR_WATCHDOG`；宽松的 limit 不触发 | `ccl_watchdog_test` | 发现问题 F1 |
| TP10 | 1–4 个引擎并发运行时随机复位：复位期间引擎空闲、无请求，复位后能恢复 | `ccl_reset_test` | 完成 |
| TP11 | 其余 opcode：0x11–0x15、0x17、0x20、0x31、0x52、0x53、0x32–0x34、0x36、0x38、0x39、0x44 | `ccl_opcode_test` | 发现问题 F2（0x52），其余完成 |
| TP12 | 参数边界：最小/最大尺寸、满量程 INT8、INT32 饱和、shift 到 31、ReLU6、bias | `ccl_opcode_test`（30% launch 用边界值） | 发现问题 F2，其余完成 |
| TP13 | launch 后立即打乱全部 launch 字段，引擎应使用 start 时锁存的值 | `ccl_opcode_test` | 完成 |
| TP14 | `ENABLE_CNM=0`（ASIC 配置）：0x20/0x21 返回 `ERR_OP`，其余结果不变；`ENABLE_MATRIX_B_CACHE=0` 结果不变 | regress 中两个选项构建 | 完成 |
| TP15 | 写入账本：每个写入的字节都必须是预期结果字节 | 所有测试 | 完成 |
| TP16 | 引擎报 done 时，它已接收的读必须全部返回（SPEC：已接受的读取须 drain） | 所有测试 | 发现问题 F1 |
| TP17 | 约束随机混合：26 个 opcode、随机参数（25% 用边界值）、随机地址偏移、每个 launch 随机注入一种故障（保护读/写、parity、watchdog，约 30%），另有随机 abort（4%）和复位（2%） | `ccl_mixed_test` | 见第 6 节 |
| TP18 | 反压档位随机切换：normal（100%，延迟 2）、slow（ready 50–90%，延迟 1–8）、bursty（ready 20–90%）、starve（50–300 周期不接收） | `ccl_mixed_test` 的 phase 线程 | 见第 6 节 |
| TP19 | 同一引擎背靠背启动：上一个 done 后立即启动下一个，不插空闲周期 | `ccl_b2b_test` | 完成 |
| TP20 | SPAD 地址上界：0x10、0x35、0x43、0x20、0x30 的数据刚好到 SPAD 末尾（应成功）和越过末尾（应报保护错误） | `ccl_boundary_test` | 完成 |
| TP21 | 非法配置：10 个 opcode × 4 种（尺寸为 0、src 未对齐、dst 未对齐、引擎特有的非法字段）。预期 `ERR_CONFIG` 且不写 SPAD；Conv 启动时不检查对齐，由 SPAD 对第一个未对齐访问报 `ERR_SPAD` | `ccl_config_test` | 完成 |
| TP22 | SFU legacy 状态机：stream fast path 不接的形状（softmax/causal softmax 长度 257–320，LayerNorm/RMSNorm 长度 1025–1100，dst 与 src 部分重叠的 residual/GELU/SiLU/requant），叠加 TP17 的故障组合和随机 abort | `ccl_sfu_legacy_test` | 完成（修复 F3 后） |
| TP23 | KV_WRITE append 模式：Matrix-B token append（`flags=8'h01`，SPEC）和 QK-compatible append（`flags=8'h02`，research RTL 合同），全部合法 length×capacity、随机 head/token，叠加故障组合；20% launch 用非法几何或 flag，预期 `ERR_CONFIG` 且不写 | `ccl_kv_append_test` | 完成（修复 F4 后） |
| TP24 | FP16/BF16 dot 特殊值：NaN、±Inf、±0、subnormal、接近两端的指数（乘积上溢为 Inf、下溢为 FP32 subnormal 或 0） | `ccl_fp_special_test` | 完成（修正 golden model M1 后） |
| TP25 | GEMM accumulate epilogue（0x30/0x31 `flags[7]`，SPEC CAP2[9]）：`C = sat32(C_old + R)`，旧值含接近 ±2^31 的饱和用例 | `ccl_opcode_test`、`ccl_mixed_test`（0x30/0x31 约 1/3 launch） | 完成（补 golden model M2 后） |
| TP26 | SFU legacy 状态机 watchdog 扫描：固定 SPAD 时序，7 种短 rowop/residual 形状（dst 与源重叠，走 legacy），先测命令时长，再用每个小于时长的 watchdog limit 重发同一命令（数据每次恢复），watchdog 在命令经过的每个状态各触发一次。scoreboard：limit>3 且命令按 bench 时钟在 limit 内正常完成时，改按 golden 检查结果 | `ccl_sfu_wd_sweep_test` | 完成（修复 F5 后；修复后 0 次“比 limit 短”） |
| TP27 | SFU INT8 输出模式：0x36 线性打包（`flags[4]`，含不满一个字的尾字）、Matrix-A tile 打包（`flags[5]`）、四舍五入（`flags[7]`）；0x35 可编程 LUT（`flags[7]`）及同样的打包；shift 0–31。1/4 的 launch 是 SPEC 规定的非法组合（tile 不带 pack、tile 形状/长度不符、0x35 pack 不带 LUT 位、LUT 未对齐或与 dst 重叠、`flags[7]` 时 dst 与 src0 部分重叠），预期 `ERR_CONFIG` 且不写；合法 launch 叠加 TP17 的故障组合 | `ccl_sfu_mode_test` | 完成（golden model 新增 `predict_sfu_byte_mode`） |
| TP28 | 同周期 abort × watchdog 优先级：7 个引擎各跑一条固定命令，watchdog limit W∈{6,11,20}，abort 在 launch 后 W−6..W+6 周期扫描，使部分 launch 的 abort 与 watchdog 同周期 | `ccl_prio_test` + tb 优先级监视器 | 完成 |
| TP29 | SPEC 边界：FP 奇数长度，最后一个字的高半字两个操作数都填 NaN，不得参与计算（REQ-CL-026）；KV 地址运算：token/head 乘积、两者之和、最后一个字地址越过 2^32 时报 `ERR_CONFIG` 且不发请求，不溢出但越过 SPAD 时报 `ERR_SPAD`（REQ-CL-025）；Conv 宽度 128 合法、129 报 `ERR_CONFIG`（REQ-CL-024）；Matrix dst 4 字节对齐但非 16 字节对齐：走 32 bit 写回退路径，带 accumulate 时报 `ERR_CONFIG`（Line 合同 v1.5） | `ccl_boundary2_test` | 完成 |
| TP30 | 每一对引擎（21 对）同周期 done（REQ-PC-005）：先单独测出每个引擎命令的时长，较长的先启动，较短的按时长差延迟启动，按实测 done 差值自适应调整，直到两个 done 落在同一周期；另有 5 组三个引擎同周期 done。各条命令的结果照常与 golden 比对。SPAD 口设为独立（`single_grant=0`），避免仲裁改变命令时长 | `ccl_same_done_test` | 完成（每个种子两两 21/21、三个 5/5） |
| TP32 | 每个周期的 abort 和 watchdog：7 个引擎各跑一条固定命令（每次操作数相同），先测时长 L，abort 依次放在 launch 后第 1..L−1 个周期，再把 watchdog limit 依次设为 1..L−1。另有 3 条变体命令经过默认命令不走的状态：scalar 0x11 带 bias、Matrix GEMM 带 bias 且 K=8、SFU stream LayerNorm（除法和开方阶段）。命令经过的每个状态都会遇到这两种终止，“状态 → ERROR” 弧不再依赖随机时机 | `ccl_err_sweep_test` | 完成（修复 F7 后；每个种子约 3,400 个 launch）；O1 已写入 SPEC（REQ-CL-029）。2026-12-09 加变体 2：Matrix 0x52 B bulk fill 两个 panel（M=1、N=32、K=32）、SFU legacy LayerNorm（长度 20、gamma=1、带 beta）、KV byte-scatter append |
| TP33 | 功能覆盖收敛（按 cov7 的缺口）：宏 opcode 0x40–0x42 到达 cluster 时落到 scalar，必须报 `ERR_OP` 且不访问 SPAD；26 个 opcode 各在 launch 后 1–24 周期 abort 一次；SPAD 读延迟 1（比产品的 2 快）下 26 个 opcode 各跑普通与边界参数，再跑 60 个并发带故障的 launch | `ccl_cov_close_test` | 完成 |
| TP34 | FSM 弧收敛（按 int2 的 FSM 缺口）：SFU legacy LayerNorm 长度 16/32（均值、方差的 2 的幂精确除法）和 20，gamma 取自 src1 或 src1=0，beta 开/关；legacy RMSNorm src1=0；legacy REQUANT_I8 线性 INT8 打包（dst 在 src0 下方一个字，不走 stream）；Matrix 字模式 bias（bias 基址非 16 字节对齐）上的 protection 和 parity；Matrix 0x52 B bulk fill 配 4 字节对齐、非 16 字节对齐的 dst（每个 panel 经 `ST_NEXT` 结束）；FP 先出 abort/parity/protection/watchdog 错误，再发配置非法的命令。然后同样的形状叠加 TP17 故障组合、和其他引擎并发 40 次 | `ccl_fsm_close_test` | 完成；发现 F8、F9 |
| TP31 | 完成字段：所有成功完成比对 `result`、`element_count`，检查 `cycle_count` 上界 | 所有测试 | 发现问题 F6（仅 accumulate 的 result 字） |
| TP35 | SPAD 故障 × abort/watchdog 优先级（SPEC §4.2.2）：7 个引擎 × 4 种故障（首个读 protection、首个读 parity、5 个好读之后的 parity、首个写 protection），每种故障先单独跑一次（操作数、故障、时序每次相同），测出引擎看到故障的周期 D，再把 abort 放在 launch 后 D−8..D+4 各一次、watchdog limit 设为 D−8..D+4 各一次。tb 优先级监视器按引擎自己的 SPAD 错误输入逐周期记录 abort / watchdog / protection（FP 分读、写）/ parity：首个事件周期有两类以上同时成立时，完成码必须符合 §4.2.2 表（所有引擎严格）；首个事件之后出现其他事件时，FP 和 Matrix（O2 修复后）按“先采到的错误保持”严格检查，Scalar/CNM/SFU 按结果分类统计（O2）。最后写回阶段（FP `ST_WRITE`、SFU stream `P_FINISH`）不采 abort/watchdog（REQ-CL-029），不算事件。scoreboard 接受注入码、`ERR_ABORT`，或（watchdog 扫描时）`ERR_WATCHDOG`，仍检查 late write 和前缀 | `ccl_prio2_test` + tb 监视器 | 完成；同周期 0 错；发现 O2（Matrix 已修复） |
| TP36 | 数据/形状边界：Matrix GEMM bias 接近 ±(2^31−1)（post-process 饱和，含 shift、ReLU）及 accumulate 旧值接近同侧极值（epilogue `sat_add_i32` 饱和）；FP BF16 乘积接近 2^127 时和上溢为 ±Inf、Inf 加有限值、x·y + x·(−y) 精确抵消为 +0、大项抵消后剩小项、尾数 24 个 1 舍入进位上溢为 +Inf、1−2^−24+1 舍入进位为 2.0、和落入 FP32 subnormal；SFU legacy REQUANT_I8 tile 打包（`flags=0x30`，dst 在 src0 下方一个字）4×4..16×16；0x53 线性输出（`aux0[7]`）N=4（M=4、64）和 N=16（M=16、32、128）；0x53 tile forwarding：16×16 capture（`aux0[5]`）后接 consume（`aux0[6]`，src0 = 上一条的 dst，K=4），K1=1/2/4、N2=16/32，另有一次 src0 不等于 tag（不命中）。forwarding 不得改变结果。2026-12-09 补：0x53 M 不是 16 的倍数（线性 N=16/N=4 和 tile 输出，走非 ping-pong 的逐 line 写回）；60 个随机 Matrix 形状（0x30 M/N=4..64、K=1..16、bias/shift/激活随机；0x52 M=1..16、N≤16 或 32..128、K=1..80、bias 随机，1/8 用非法 N 预期 `ERR_CONFIG`），一半在 SPAD 反压下 | `ccl_edge_test` | 完成；修正 golden model M4、M5 |
| TP37 | 完成计数精确值：干净完成时 `cycle_count` 必须等于 bench 测得的 launch→done 边沿数减 1（7 个引擎在 opcode、mixed（含反压）运行中实测都恒为 1，之后改为严格检查，替代 TP31 的上界检查）；scoreboard 输出各引擎差值直方图 `CCL_CYCLE_GAP` | 所有测试 | 完成 |
| TP38 | SFU legacy 多 pass 算子后续 pass 的 SPAD 故障：softmax/causal softmax（长度 260/270，3 个 pass）、RMSNorm（1030 走第二遍读、40）、LayerNorm（1030 带 beta 5 个读阶段、40 带 beta、20 走 row cache）、residual（dst 与 src0 重叠）。每条命令先单独跑一次测出读数 R，再在每个 pass 边界（L−1、L、L+1、2L−1…、R−1）各注入一次 parity；在第 L、L+1、2L、2L+1、R−2 个读之后把源区（src0/gamma/beta）改成受保护，打到第二、三个 pass 的 protection；gamma（src1）、beta、residual 第二源静态保护 | `ccl_sfu_phase_test` | 完成；每 pass 的 protection/parity 分支全部覆盖 |
| TP39 | 按 int6 缺口逐条复查后补的三类：(1) Mixed FP 深度抵消：乘积依次为 1、−2^−k、−1，累加值先是 1−2^−k，再加 −1 后剩 2^−k，FP32 加法器归一化左移 k 位（k=13..24；BF16 与 FP16 各一遍，正负号各一遍；FP16 在 k>14 时用 2^−12·2^−(k−12) 两个正规数相乘）。25、26 位的移位要求两个不同 FP32 值的相对差小于 2^−24，不存在；(2) 配置检查逐项单独成立：conv/depthwise conv 分别只让 height<3、width<3、width>128 之一成立，再跑合法边界 width=3 和 128；KV append 两种模式下 length=6/10/14 且 `src1_stride` 与 capacity 一致（只有“length 不是 4 的倍数”这一项成立）、src0 跨过 2^32（只有源地址溢出这一项成立），以及 0x44 带 append flag（append 只为 0x43 定义，必须报 `ERR_CONFIG`）；(3) 0x53 tile forwarding consume 在 SPAD 读延迟 1 和 2 下，N2=16/32/64、K1=4/2，另有一次不命中 | `ccl_cov2_test` | 完成；Matrix 非 stage 的 k+2 prefetch kick（1740 行）在延迟 1 下仍未触发，归为时序项 |
| TP40 | Matrix cond 缺口（int7 复查）：(1) 合同检查逐项单独成立，都紧跟一次 16×16 capture（forwarding tag 有效）：0x52 的 M>16、N=272、K=0、transpose A/B、两个 instance、任一 batch stride；0x53 线性输出带 transpose A/B、batch stride、两个 instance、N=4 且 M=68、N=16 且 M=516；capture 带两个 instance、batch stride、N=32、M=32；consume 带 src0 batch stride、两个 instance、transpose A、K=2、M=32；0x53 tile 输出的 dst batch stride 不是 16 的倍数、dst 不对齐 16 字节；0x30 只有 M=0 或 K=0。全部 `ERR_CONFIG`；(2) 合法但以前没发过的：`instance_count=0`（按 1 处理）的 0x30 和 capture/consume；单 instance 的 0x30 带不对齐的 dst batch stride；src0 等于 tag 但不带 consume 的 0x53（从 SPAD 读 A）；出错命令清掉 tag 后的 consume（不命中）；0x53 tile 输出 N=8；(3) 0x31 batch GEMM 多行、多列 tile（M/N 到 48），带 transpose A/B、accumulate、不对齐 16 字节的 dst batch stride（不走 output overlap）；0x30 N=80（5 个列 tile，B tile cache 不启用）、M=48；(4) 一条 accumulate + bias 的 GEMM（16×32，K=4，1,328 拍，184 个读）：abort 放在每一拍、watchdog 设为每一拍、每个读位置注入 parity（SPAD 延迟 2 全扫，延迟 10 每 3 个读一次）、bias 或 dst（accumulate 读）窗口保护；(5) 写保护落在一个 16 字节输出块：32×32 GEMM 的 output-overlap 写回、tile capture、0x53 逐 line 写回（M=20），各取多个位置 | `ccl_mx_cov_test` | 完成 |

### Feature → 验证点矩阵

按 SPEC 的 feature 逐项列出边界和异常验证点。REQ 编号见
[Compute Cluster UVM Testplan](../../../../docs/compute_cluster/COMPUTE_CLUSTER_UVM_TESTPLAN_ZH.md)。
状态：**覆盖**表示有检查且回归通过；**部分**表示只覆盖了一部分，说明见备注；
**不覆盖**表示不在本环境范围内，写明原因。

| Feature | 正常 / 边界验证点 | 异常验证点 | REQ | TP | 状态 |
|---|---|---|---|---|---|
| Launch 与 opcode 译码 | 26 个 opcode 逐一启动；同一引擎背靠背 | 不存在的 CNM 引擎报 `ERR_OP`；宏 opcode 落到 scalar 报 `ERR_OP` | CL-001/002 | TP01、TP11、TP14、TP19、TP33 | 覆盖 |
| 字段锁存 | launch 后立即打乱全部字段（opcode、mixed、fault、SFU 模式、边界测试） | 打乱字段触发过 F4 | CL-003/004/005 | TP13、TP23 | 覆盖 |
| SPAD 握手 | ready 20–100%、读延迟 1（TP33 固定 1）–8、starve 50–300 周期、单/多 grant | 故障时只能撤销未接收的请求 | CL-006/007/014 | TP03、TP04、TP18 | 覆盖 |
| 写回与写入账本 | 每个写入字节都在预期之内 | 选择性翻转 1 bit 必须被发现 | CL-008/015 | TP05、TP15 | 覆盖 |
| 完成归属与完成字段 | 唯一 done、`result`/`element_count`/`cycle_count` | — | CL-011/012/013/028 | TP31 | 覆盖：F6 已写入 SPEC，严格检查 |
| 并发 | 21 对引擎同时 busy（随机测试 21/21）；21 对、5 组三个引擎同周期 done | — | PC-001/005 | TP02、TP30 | 覆盖 |
| 保护错误 | 读/写、整个窗口或命令中途 16 字节、Matrix line 写 | 故障后不再写；错误前缀连续 | CL-017/027 | TP06 | 覆盖 |
| 奇偶错误 | 第一笔或第 N 笔读、word/banked/CNM 口 | 同上 | CL-017/027 | TP07 | 覆盖 |
| Abort | 1–4 个引擎并发时随机时刻 | 已接收的读 drain 后才 done | CL-017/019 | TP08、TP16 | 覆盖（F1 修复后） |
| Abort / watchdog 时机 | 每个引擎的命令每个周期各 abort 一次、watchdog 一次；limit 边界（W 允许 W 个 busy 周期） | 终止时等共享除法器空闲；终止与除法/开方完成同周期 | CL-019/027/029 | TP09、TP26、TP32、TP33 | 覆盖（F1、F5、F7 修复后）；边界按 REQ-CL-029 |
| 同周期故障优先级 | abort 与 watchdog 同周期 | 7 个引擎按 SPEC §4.2.2 | CL-019 | TP28 | 覆盖；protection/parity 与 watchdog 同周期未定向构造 |
| 复位 | 1–4 个引擎并发时复位，之后恢复 | 复位期间无 busy/done/请求 | CL-018 | TP10 | 覆盖 |
| 非法配置 | 10 个 opcode × 4 类（尺寸 0、未对齐、引擎特有字段） | 报 `ERR_CONFIG` 且不写 | CL-027 | TP21 | 覆盖 |
| Scalar INT8 | 满量程 INT8、INT32 饱和、shift 0–31、ReLU6、bias | SPAD 地址上界（刚好到末尾 / 越过末尾） | CL-020 | TP12、TP20 | 覆盖 |
| CNM | K/M 边界、四通道错拍响应 | 通道 parity | CL-009/021 | TP07、TP11 | 覆盖 |
| Matrix | 宽 N GEMV、batch、转置、bias、accumulate 含 ±2^31 饱和；dst 4 字节对齐回退 | accumulate 时 dst 未对齐报 `ERR_CONFIG`；0x52/0x53 accumulate 位非法 | CL-010/022 | TP11、TP25、TP29 | 覆盖（F2 修复后） |
| SFU | stream 与 legacy 两条路径、INT8 输出模式、LUT、rowop 长度上界 | 非法模式组合报 `ERR_CONFIG`；合法输入不得报 `ERR_NUMERIC` | CL-023 | TP22、TP26、TP27 | 覆盖；0x3a/0x3b research opcode 不覆盖（不在 SPEC ABI） |
| Conv 3×3 | 高/宽 3、宽度 128 | 宽度 129 报 `ERR_CONFIG`；未对齐由 SPAD 报 `ERR_SPAD` | CL-024 | TP21、TP29 | 覆盖 |
| KV cache | 读/写、两种 append 模式、全部合法 length×capacity | 地址溢出报 `ERR_CONFIG`、越过 SPAD 报 `ERR_SPAD` | CL-025 | TP23、TP29 | 覆盖（F4 修复后） |
| Mixed FP | NaN、±Inf、±0、subnormal、乘积上溢/下溢 | 奇数长度尾部 NaN 不参与 | CL-026 | TP24、TP29 | 覆盖 |
| 构建选项 | `ENABLE_CNM=0`、`ENABLE_MATRIX_B_CACHE=0` | — | — | TP14 | 覆盖 |
| 共享区隔离 | — | 并发命令输出区重叠 | PC-008 | — | 不覆盖：SPEC 定义为软件责任（out-of-contract） |
| 仲裁公平性 | — | — | PC-006 | — | 不覆盖：`ai_spad_arbiter` 在 cluster 之外，属于全芯片环境 |

### 故障后撤销未接收的请求（已写入 SPEC）

本环境发现：引擎检测到故障后，会撤销尚未被接收的请求。例如 Matrix 在 line
写保护错误后撤销 prefetch banked 读，SFU 和 FP 在收到 parity 响应后撤销 word
请求。原 SPEC 只允许 Matrix banked parity 这一种情况。2026-12-07 经 owner 决定，
这条规则已写进 SPEC_ZH（“故障终止时撤销未接受的请求”）和 SPEC.md：只能撤销，
不能改成另一个请求；已接受的读取仍须 drain；故障后不得再发起新的结果写入。
SVA 只在响应模型记录到该引擎故障后才接受撤销，`c_*_fault_drop` cover 计数。

## 5. 覆盖率目标

- 功能覆盖（`ccl_coverage`）：opcode、引擎、反压/延迟档位、并发度、错误码，以及
  它们的交叉。目标是适用 bin 100%，不适用的 bin 写明原因后排除。
- 代码覆盖（`tb_ccl_top.dut`，line/cond/FSM/branch/toggle）：完成 TP06–TP15 后
  再逐项分析未覆盖项，排除项需写明原因。
- FSM 覆盖从 2026-12-08 起用 `-cm_fsmresetfilter sim/ccl_fsm_reset.cfg` 过滤
  `resetn`/`aresetn` 为 0 时的异步复位弧（每个状态 → IDLE）。abort 和 watchdog
  弧（每个状态 → ERROR）仍计入。

## 6. 当前结果

2026-12-07，VCS V-2023.12-SP1，`make regress`：默认构建 42 次运行（smoke、
selfcheck，以及 random、stress、prot、parity、abort、watchdog、reset、opcode
各 5 个种子），另加两个选项构建各 3 次运行（smoke、random、opcode）。

- 通过：smoke、selfcheck、random、stress、reset 全部种子；opcode 4/5 个种子；
  两个选项构建的 6 次运行（运行前已修正一个环境问题：`ERR_OP` 不要求注入故障）。
- 失败，原因都是 RTL 问题（第 7 节）：
  - prot 5/5、parity 3/5、abort 3/5、watchdog 5/5：F1。
  - opcode 种子 4：F2。
- 结果：`CCL_REGRESS_FAIL failed=17 runs=48`，17 个失败全部来自 F1/F2。
- 写入账本：48 次运行共检查 420,396 个写入字节，0 个意外写入。
- reset：5 个种子共 50 次复位，丢弃 86 个在途 launch，复位后的 smoke 全部通过。
- opcode：每个种子 96 个 launch，覆盖 18 个 opcode，launch 字段在启动后被打乱。
- 合并后的覆盖率（默认构建 42 次运行，包括失败的运行，`tb_ccl_top`）：
  - 代码覆盖：line 80.8%，cond 78.1%，toggle 82.2%，FSM 50.9%，branch 81.3%。
  - assert 77.3%，功能覆盖 88.7%。
  - 与 TP06–TP08 时相比：line 66.9% → 80.8%，FSM 33.6% → 50.9%，branch 55.4% → 81.3%。

### 2026-12-08 覆盖率推进

VCS V-2023.12-SP1，`tmp/verify-cluster-fix` 工作树（本分支 + `fix/cluster-fault-drain-gemv-wide`
的 F1/F2 修复，再加下面的 F3/F4/F5 修复），`make regress RUN_STAMP=cov4`：

- `CCL_REGRESS_PASS runs=85 default_build=75 option_builds=10`。
- 新增测试：`ccl_sfu_legacy_test`、`ccl_kv_append_test`、`ccl_fp_special_test` 各 5 个种子，
  `ccl_sfu_wd_sweep_test` 1 次（每次约 1,100 个检查）。
- 合并后的覆盖率（默认构建 75 次运行，`tb_ccl_top.dut`）：

| 指标 | 之前（59 次运行） | 现在（75 次运行） |
|---|---:|---:|
| line | 83.55 | 89.66 |
| cond | 81.15 | 84.97 |
| toggle | 83.78 | 84.73 |
| FSM | 58.75 | 84.88（含复位弧过滤，见第 5 节） |
| branch | 83.07 | 89.05 |
| 功能覆盖（group） | 94.46 | 94.54 |

- 变化最大的模块：KV FSM 36.8 → 93.1；SFU core FSM 33.8 → 81.6（legacy 状态
  21/44 → 41/44）；FP16 乘法器 line 70.8 → 98.6（u_mul）；Matrix FSM 70.7 → 79.7。
- 尚未覆盖、写明原因的项：
  - SFU `ST_RP_*`（0x3b TENSOR_REPACK）和 0x3a RESIDUAL_REQUANT：research opcode，
    不在 SPEC ABI，没有 golden model；不加测试。
  - `c_word_fault_drop` 口 0（scalar）和口 3：F1 修复后，这两个引擎故障后不再撤销
    未接收的请求。SPEC 只允许撤销，不要求撤销，所以是合规行为。
  - toggle：SPAD 地址高位（512 KiB 之上）不会翻转；按产品 SPAD 大小属实。

### 2026-12-09 按 feature 提取验证点后的推进

VCS V-2023.12-SP1，`tmp/verify-cluster-fix` 工作树（F1–F5 修复，再加 F7 修复），
`make regress RUN_STAMP=cov7`：

- `CCL_REGRESS_PASS runs=107 default_build=93 option_builds=14`。
- 新增测试 TP27–TP32（第 4 节）；fault 测试打开 launch 字段打乱；新增错误前缀、
  同周期优先级和完成字段三种检查（第 2 节）。
- 检查量（默认构建 93 次运行）：16,304 个 launch，12,430 个按 golden 或注入码检查；
  写入账本 1,765,736 字节，0 个意外写入；错误前缀检查 3,045 次，0 错；完成字段
  检查 6,275 次，0 错，另有 F6 计数 67 次；同周期优先级每个引擎 3 次巧合，0 错；
  O1 尾段内正常完成 28 次。
- 合并后的覆盖率（`tb_ccl_top.dut`）：

| 指标 | cov4（75 次运行） | cov7（93 次运行） |
|---|---:|---:|
| line | 89.66 | 90.29 |
| cond | 84.97 | 86.34 |
| toggle | 84.73 | 84.89 |
| FSM | 84.88 | 87.56 |
| branch | 89.05 | 89.70 |
| 功能覆盖（group） | 94.54 | 94.27 / 94.85 / 100 / 100（launch / done / pair busy / pair done） |

- FSM 剩 49/375 条弧未覆盖。与 cov4 相比只少了 CNM 一个 lane controller 的
  `ST_PREFETCH_A → ST_ERROR`（随机时机碰到的，另外三个 lane 已覆盖），其余
  cov4 靠随机碰到的 “状态 → ERROR” 弧现在由 TP32 确定命中。

### 2026-12-09 产品 RTL 上的回归与功能覆盖收敛（int2）

`integration/merge-20261209`（400 MHz research 线，含 F1–F5、F7 修复，加本环境），
VCS V-2023.12-SP1，`make regress RUN_STAMP=int2`：

- `CCL_REGRESS_PASS runs=112 default_build=98 option_builds=14`。第一次（int1，107 次）
  有 2 次失败，都是 `ccl_err_sweep_test` 的 FP 尾段（产品 RTL 是 3 个周期，见 O1），
  按 REQ-CL-029 修正 bench 规则后全部通过。
- 检查量（默认构建 98 次运行）：17,115 个 launch，13,065 个按 golden 或注入码检查；
  写入账本 1,923,640 字节，0 个意外写入；错误前缀 3,084 次，0 错；完成字段 6,756 次，
  0 错（F6 已严格检查）；early done 0，late write 0；O1 尾段内正常完成 30 次。唯一的
  mismatch 是 `ccl_selfcheck_test` 故意注入的写错误（scoreboard 抓到）。
- 合并覆盖率（`tb_ccl_top.dut`）：

| 指标 | cov7（main RTL + 修复） | int2（产品 RTL） |
|---|---:|---:|
| line | 90.29 | 90.47 |
| cond | 86.34 | 86.29 |
| toggle | 84.89 | 84.68 |
| FSM | 87.56 | 87.62 |
| branch | 89.70 | 89.69 |
| 功能覆盖 launch / done / pair busy / pair done | 94.27 / 94.85 / 100 / 100 | **100 / 100 / 100 / 100** |

- 功能覆盖的 cov7 缺口全部关闭：SPAD 读延迟 1（`cp_lat.fast` 和 7 个引擎 cross）、
  0x33 × abort 由 TP33 覆盖；`ERR_OP` 由 TP33 的宏 opcode 覆盖（scalar）；0x3a/0x3b
  research opcode 和 “CNM 已构建时的 CNM `ERR_OP`” 写明原因后排除。
- 代码覆盖仍未收敛的部分（下一步）：FSM 未覆盖弧需逐条分为可达（补定向）和不可达
  （写明原因，最好用 VC Formal FCA 证明）；protection/parity 与 watchdog 同周期尚未
  定向构造。

### 2026-12-09 FSM 弧收敛（int3 / int4）

`nmaforge-v1.7.2-400mhz` 加 F8、F9 修复，VCS V-2023.12-SP1：

- 新增 TP34（`ccl_fsm_close_test`，5 个种子）和 TP32 变体 2。TP34 第一次运行就发现 F8、F9（见第 7 节）。
- `make regress RUN_STAMP=int3`：`CCL_REGRESS_PASS runs=117 default_build=103 option_builds=14`。
  int3 后把 TP32 变体 2 的 LayerNorm 从长度 16 改成 20（长度 ≤16 走 cache，不经过 `ST_LN_VAR_WAIT`），
  重跑 `make regress RUN_STAMP=int4`：同样 117/117 通过。
- int4 检查量（默认构建 103 次运行）：19,467 个 launch，13,940 个按 golden 或注入码检查；写入账本
  1,711,720 字节，0 个意外写入；错误前缀 3,848 次，0 错；完成字段 6,305 次，0 错；early done 0，
  late write 0。唯一的 mismatch 仍是 `ccl_selfcheck_test` 故意注入的写错误。
- 合并覆盖率（`tb_ccl_top.dut`）：

| 指标 | int2 | int4 |
|---|---:|---:|
| line | 90.47 | 91.87 |
| cond | 86.29 | 87.47 |
| toggle | 84.68 | 84.77 |
| FSM | 87.62 | **92.68** |
| branch | 89.69 | 91.01 |
| 功能覆盖 launch / done / pair busy / pair done | 100 / 100 / 100 / 100 | 100 / 100 / 100 / 100 |

- FSM 剩下 31 个未覆盖项（状态 + 弧，按 module 计），逐条看过 RTL，都不可达或不属于产品配置。
  除掉这些项后 FSM 为 100%：

| 类别 | 未覆盖项 | 原因 |
|---|---|---|
| research opcode | SFU `ST_RP_*`（0x3b TENSOR_REPACK）4 个状态及其弧、`ST_IDLE->ST_RP_SETUP`；`ST_VEC_B_WAIT->ST_VEC_A_REQ`（只有 0x3a RESIDUAL_REQUANT 打包） | 0x3a/0x3b 只在隔离的研究分支实现，不属于产品 ABI（见 SPEC_ZH 的研究候选说明），产品 bench 不发 |
| 死代码 | SFU `ST_RMS_WRITE->ST_VEC_WRITE` | 只有 RMSNorm/LayerNorm 进入 `ST_RMS_WRITE`，其中 `op_r==OP_RESIDUAL_I32` 分支永远不成立 |
| 参数 | Matrix `ST_MAC->ST_A_REQ`、`ST_PREFETCH_WAIT->ST_A_REQ`、`ST_A_REQ->ST_PREP_MAC` | 只在 `ENABLE_NEXT_K_PREFETCH=0` 时存在（产品为 1）；进入 `ST_A_REQ` 的其他路径都把 `k_group_r` 清零，`gemv_a_line_reuse` 不成立。Matrix block 的 `core-no-prefetch-*` 目标覆盖这个配置 |
| 条件排除 | Matrix `ST_ERROR->ST_ERROR_DRAIN`、`ST_IDLE->ST_ERROR_DRAIN` | abort/watchdog 分支要求 `state_r` 不是 `ST_ERROR`/`ST_ERROR_DRAIN` 且 `busy`；IDLE 时没有在途的 banked 请求。Matrix formal `ap_idle_does_not_enter_error_drain`、`ap_error_does_not_reenter_error_drain` 证明这两条 |
| 条件排除 | CNM core `ST_ERROR->ST_DRAIN`、`ST_IDLE->ST_DRAIN`；lane controller `ST_IDLE->ST_ERROR`（4 个实例） | 分支要求 `busy`（core 还要求不在 `ST_ERROR`/`ST_DRAIN`）；`busy` 与离开 IDLE 同拍置 1，回到 IDLE 时同拍清 0 |
| 条件排除 | SFU stream `P_FINISH->P_DRAIN` | 终止分支要求 `phase_r` 不是 `P_DRAIN`/`P_FINISH`（最后写回不可打断，REQ-CL-029） |
| 条件排除 | FP `pending_error_r` 从 ABORT/CONFIG/PARITY/WATCHDOG 到 PROTECTION（`ST_WRITE` 的写保护） | 只有 `pending_error_r==ERR_NONE` 时才进入 `ST_WRITE`，所以 `ST_WRITE` 里的前一个值只能是 NONE |

- 这些排除还没有做成 URG exclusion 文件；条件排除项计划用 VC Formal FCA 逐条证明。
- 剩下的 line/cond/branch/toggle 缺口还没逐项分析（下一步）。

### 2026-12-09 优先级、数据边界和计数精确值（int5）

同一 RTL（`nmaforge-v1.7.2-400mhz` + F8/F9），VCS V-2023.12-SP1。新增 TP35（`ccl_prio2_test`，1 个种子，
确定性扫描约 550 个 launch）、TP36（`ccl_edge_test`，5 个种子）、TP37（scoreboard 严格检查）。

- `make regress RUN_STAMP=int5`：`CCL_REGRESS_PASS runs=123 default_build=109 option_builds=14`。
- 检查量（默认构建 109 次运行）：20,306 个 launch，14,453 个按 golden 或注入码检查；写入账本
  1,884,020 字节，0 个意外写入；错误前缀 3,902 次，0 错；完成字段 6,598 次，0 错（含 TP37
  `cycle_count == launch→done − 1`）；early done 0，late write 0；watchdog 备选码接受 125 次；
  tb 优先级监视器 0 错（同周期严格、FP 跨周期严格）。唯一的 mismatch 仍是 `ccl_selfcheck_test`
  故意注入的写错误。
- TP35 跨周期统计见 O2（Scalar/CNM/SFU/Matrix 与“先采到的保持”不同，只统计不判失败）。
- TP36 发现 golden model 问题 M4（0x53 线性输出 N=4），已按 SPEC 修正；目标行全部覆盖：Matrix
  `post_process_matrix`/`sat_add_i32` 两端饱和、FP32 加法器舍入进位（上溢为 Inf 和有限值）、
  精确抵消为 +0、SFU legacy tile 打包、0x53 线性输出、tile forwarding consume（每个种子 3 次命中）。
- 合并覆盖率（`tb_ccl_top.dut`）：

| 指标 | int4 | int5 |
|---|---:|---:|
| line | 91.87 | **93.41** |
| cond | 87.47 | **89.35** |
| toggle | 84.77 | 85.00 |
| FSM | 92.68 | 92.68 |
| branch | 91.01 | **92.76** |
| 功能覆盖 | 100 | 100 |

- 没有单独做的：abort 与 launch 同一个边沿（现有 driver 最早在 launch 后 1 个周期 abort）；其余
  abort/reset 边界已由 TP10、TP30、TP32 覆盖。FP32 加法器 subnormal 舍入进位到最小正规数
  （`ai_fp32_add.v` 163–165 行）仍未覆盖：BF16/FP16 乘积凑不出需要舍入的 subnormal 和。

### 2026-12-09 O2 的 Matrix 修复、SFU 分 pass 故障、Matrix 形状扫描（int6）

`nmaforge-v1.7.2-400mhz` 加 O2 的 Matrix 修复（`ai_tensor_matrix_core.v`：protection/parity 分支在
`ST_ERROR`/`ST_ERROR_DRAIN` 中不改原因码），VCS V-2023.12-SP1。新增 TP38（`ccl_sfu_phase_test`），
TP36 补 0x53 非 16 倍数 M 和 60 个随机 Matrix 形状；golden model 补 M5（0x52 形状合同）。

- `make regress RUN_STAMP=int6`（在单独 worktree `NMAForge-v172dv` 上）：
  `CCL_REGRESS_PASS runs=124 default_build=110 option_builds=14`。
- 检查量（默认构建 110 次运行）：20,793 个 launch，14,938 个按 golden 或注入码检查；写入账本
  2,774,760 字节，0 错；错误前缀 3,945 次，0 错；完成字段 6,944 次，0 错；early done 0，late write 0；
  tb 优先级监视器 0 错（Matrix 跨周期也严格检查）。唯一的 mismatch 是 `ccl_selfcheck_test` 故意注入的。
- 顶层 gate（同一 RTL）：`make ai_smoke`、`make ai_cnm_signoff`、`make ai_run AI_RANDOM_CASES=20
  AI_SEED=12345` 通过；Matrix block `core-random-regress`（3 个种子）通过。
- Matrix `fsm-guards` formal（VC Formal V-2023.12-SP2）：5/5 proven、2/2 covered、无 setup 问题。
  F9 之后其中 4 条各需约 37.6 分钟（`ap_prefetch_wait_does_not_fall_back_to_a_req` 5 s），原 Makefile
  的 360 s 时限不够，已改为 3000 s。
- 合并覆盖率（`tb_ccl_top.dut`）：

| 指标 | int5 | int6 |
|---|---:|---:|
| line | 93.41 | **94.63** |
| cond | 89.35 | 89.52 |
| toggle | 85.00 | 85.11 |
| FSM | 92.68 | 92.68 |
| branch | 92.76 | **93.75** |
| 功能覆盖 | 100 | 100 |

- SFU legacy core 剩下的未覆盖行：research opcode 0x3a/0x3b（repack、residual requant）和除法/开方
  NUMERIC 分支（数值上不可达）。Matrix 剩下的主要是 `ENABLE_NEXT_K_PREFETCH=0` 分支、tile forwarding
  在 buffer 1 上的 copy、少数 prefetch 时序组合，下一步逐条分类。

### 2026-12-10 缺口逐条分类与 TP39（int7）

RTL：`nmaforge-v1.9-timing` 7bad77d1（V1.9 时序修改 T1/T2/T3/T7a），VCS V-2023.12-SP1，在单独 worktree
`NMAForge-ccl`（分支 `nmaforge-v1.9-ccl-cov`）上。先在 v19 RTL 上用 int6 的测试集跑了一次
（`RUN_STAMP=v19g1`，124/124），逐条看了所有未覆盖的行、branch，以及 KV/Conv 的条件，再加 TP39。

- `make regress RUN_STAMP=int7`：`CCL_REGRESS_PASS runs=126 default_build=112 option_builds=14`（TP39 两个种子，各 96 个 launch 按 golden 或预期错误码检查，0 mismatch）。
- 合并覆盖率（`tb_ccl_top.dut`，instance 视图）：

| 指标 | int6（v1.7.2 RTL） | v19g1（v19 RTL，int6 测试集） | int7 |
|---|---:|---:|---:|
| line | 94.63 | 94.70 | 94.70 |
| cond | 89.52 | 89.54 | **89.93** |
| toggle | 85.11 | 84.87 | 84.87 |
| FSM | 92.68 | 92.44 | 92.44 |
| branch | 93.75 | 93.77 | **94.26** |
| 功能覆盖 | 100 | 100 | 100 |

  v19g1 与 int6 用同一测试集，toggle/FSM 的小幅下降来自 RTL 变化（T2/T3 改了 SFU stream 的寄存器和状态推进），未逐项核对。

- TP39 打到的项：`ai_fp32_add` 归一化移位 branch 从 41/54 到 52/54（剩下的 2 个是移位 25/26，不可达）；
  KV `scatter/qk_append_geometry_error` 的“length 不是 4 的倍数”“源地址溢出”两项（0x44 带 append flag
  在 v19g1 里已经覆盖，TP39 里保留为功能检查）；Conv/DWCONV 的 height<3、width<3、width>128 单独成立，以及 DWCONV 的合法边界。
- 未覆盖行逐条分类见 `sim/ccl_line_gaps.py`（对合并后的 URG text 报告逐行归类；有任何一行没有分类就以
  exit 1 退出，所以新增的缺口不会被调整后的数字掩盖）：

| 类别 | 语句数 | 内容与理由 |
|---|---:|---|
| research | 64 | SFU legacy core 0x3a RESIDUAL_REQUANT_I8 打包、0x3b TENSOR_REPACK 全部状态。只在研究分支实现，不属于产品 ABI，产品 bench 不发 |
| numeric | 22 | SFU legacy/stream 的 `ERR_NUMERIC` 分支和除法器除零、开方 `mid==0`：epsilon 在 launch 时被强制 ≥1（causal softmax 除外，它不开方），开方结果 ≥1；除数只有 length（≠0）、开方结果、`sum_exp`（最大值项 exp=1，和 ≥1）；LayerNorm 均值的幅值 ≤ 2^31（int32 输入），`> 2^31` 不可能。BF16 乘法器的“subnormal 舍入进到最小正规数”：两个 8 bit 尾数的乘积只有 16 bit，右移后不可能舍入到 2^23 |
| dead | 28 | Matrix：只在 `!gemv_b_stream_enable_r && gemv_b_panel_cached_r` 时成立的面板缓存分支（`gemv_b_bulk_fill_request` 与 `gemv_b_stream_enable_r` 由同一条件置位，panel cache 只由 bulk fill 建立）；buffer 1 的 initial copy（进入 `ST_A_REQ`/`ST_B_REQ` 的所有路径都把 `compute_buffer_r` 清零）；2755 行（`!scalar_output_valid` 要求 `write_col_r + lane ≥ valid_cols`，与 `write_col_r + 4 < valid_cols` 矛盾）。SFU core `ST_RMS_WRITE` 的 residual 分支（已在 int4 列出）；SFU stream 721 行（写口反压时整条流水线停住，`out_advance` 在一行中途不会断，写回级不会遇到气泡）。FP 317 行（`write_protection_failure` 要求 `ST_WRITE`，该行在 `ST_RUN`） |
| param | 14 | Matrix `ENABLE_NEXT_K_PREFETCH=0` 的 k-group 推进和 `gemv_a_line_reuse`（产品为 1；Matrix block 的 `core-no-prefetch-*` 覆盖） |
| dispatch / upstream | 15 | 各引擎自己的 `ERR_OP`（Matrix、SFU、CNM、Conv、KV）：dispatcher 只把本引擎的 opcode 发给它；CNM lane controller 的 length==0：CNM core 在 launch 时已经拒绝 |
| default | 10 | 各 FSM 的 `default:` 分支 |
| defensive | 6 | FP 2 bit 在途读计数饱和的 else；Matrix 响应地址/ k-group 不符（SPAD 按序返回）；tile forwarding capture 撞上已置位的 mask 位 |
| tieoff | 6 | `ai_tensor_matrix_array` 的 bias/shift/激活/饱和：core 把这些输入接成常数，后处理在 core 里做 |
| **timing**（不排除） | 19 | Matrix 的 k+2 prefetch kick（kfold 与非 stage 两处）、kfold 中 MAC 结束时 prefetch 已到或 stream 下一组已就绪、stream bulk fill 的 next-panel kick。原则上可达，取决于 prefetch 是否在 4 拍 MAC 之内回来；TP39 在 SPAD 延迟 1 下也没打到。计划用 VC Formal cover 判定可达性 |

- 按 module 定义统计（`modinfo.txt`）：line 原始 3132/3316 = 94.45 %；排除上表中审过的 165 条不可达语句
  （timing 除外）后 3132/3151 = **99.40 %**，剩下的 19 条都是 timing 类。
- KV 剩下的 cond：`*_geometry_error` 中 capacity <4、>16、不是 4 的倍数、`src1_stride==0`、length<4 五项
  不能单独成立（capacity 只取 {0,4,8,12,16}，capacity 为 0 时 `aux0 >= capacity` 同时成立，length<4 时
  另有 length 对齐或 stride 项同时成立）。Conv 剩下的 cond 都是 IDLE 外的 start、if/else 遮蔽、非 busy 的
  spad_error 和非 conv opcode。
- cond/toggle 的剩余缺口没有逐条分类：Matrix 见下一节（int8）；SFU core 108 条、SFU stream 67 条 cond 是下一批；
  toggle 主要是宽数据/地址总线高位。

### 2026-12-10 Matrix cond 缺口（TP40，int8）

同一 RTL（7bad77d1），worktree `NMAForge-ccl`。

- `make regress RUN_STAMP=int8`：`CCL_REGRESS_PASS runs=128 default_build=114 option_builds=14`（TP40 两个种子，各约 1,800 个 launch 按 golden 或预期错误码检查，0 mismatch）。
- 合并覆盖率（`tb_ccl_top.dut`，instance 视图）：line 94.70、cond **91.13**（int7 89.93）、toggle 84.90、FSM 92.44、branch 94.31（int7 94.26），功能覆盖 100。
- Matrix core（`ai_tensor_matrix_core` module 视图）cond：int7 1862/2128（87.50 %）→ int8 1927/2128（90.55 %）；排除下表审过的 58 条后 1927/2070（93.09 %），剩下 143 条是 timing 类。
- TP40 关掉的项：0x52/0x53 合同检查各项单独成立（685、695、712、721、2302 行等全部覆盖）；0x31 多 tile
  batch 的 tile/instance 推进（1670 行）；B tile cache 在 transpose B、N>64 时不启用（509 行）；capture 写保护
  （928 行）；0x53 tile 输出 `valid_cols != 16`（652 行）。
- 剩下的 Matrix cond 按行归类见 `sim/ccl_cond_gaps.py`（按源码行归类；没有列出的行记为 timing）：

| 类别 | 内容与理由 |
|---|---|
| masked | 前一个分支已经包含这一行：1811（`overlap_abort_clear` 含 `matrix_overlap_write_fault`，overlap 写保护在上一分支处理，TP40 已测到它报 `ERR_PROTECTION`）；2382/1646（`invalid_dimensions` 含 `invalid_gemv_contract`，后者不能单独成立；`dst_batch_stride==0` 时低位不可能非 0）；1465（phase 1 只收 accumulate 响应）；852、2752（word 模式下 `scalar_output_valid` 为 0 时不写） |
| dispatch | 非 IDLE 时 start：dispatcher 只启动空闲引擎 |
| interface | parity/protection 只和 accept/response 同拍出现 |
| dead | `!gemv_b_stream_enable_r` 且 panel 已缓存（bulk fill 与 stream 由同一条件置位），bulk fill 不配 K-fold、M=1 时行数检查恒成立；capture 时 `line_store_eligible` 恒为 1（合同要求 dst 16 字节对齐） |
| param | `ENABLE_NEXT_K_PREFETCH=0` 的 k-group 推进和 `gemv_a_line_reuse`；`ARRAY_SIZE == 16` 常数 |
| error_state | 已在 `ST_ERROR`/`ST_ERROR_DRAIN` 时再来一个故障（Matrix formal 已证明对应 FSM 弧不可达） |
| **timing**（不排除） | prefetch 状态、A/B tile cache 命中、GEMV stream/panel、stage 预取与 SPAD 时序的组合。accumulate 每次只有一个读在途（phase 0 发、phase 1 收），所以 728 行“在途读满”和“发请求时有 parity 回来”只可能与下一 tile 的 prefetch 叠加；TP40 在延迟 10 下也没打到。这些没有逐条证明，计划用 VC Formal cover 判定 |


## 7. 发现的 RTL 问题

**F1：故障终止时，引擎在已接收的读返回之前就报 done。** SPEC 要求已接受的
读取必须 drain（abort 要求等待已接受的 SPAD 操作收尾；故障终止规则也要求 drain）。

| 故障 | 出问题的引擎 |
|---|---|
| watchdog | scalar、CNM、Conv、KV |
| protection | Conv、KV、CNM |
| parity | CNM |
| abort | Conv、CNM、SFU（随机时刻，少数情况） |

- CNM 最严重。[ai_banked_cnm_core.v](../../../../rtl/compute/cnm/ai_banked_cnm_core.v)
  在 watchdog 时进入 `ST_ERROR`，一个周期后就报 done，不停止四个 lane
  controller（它们只接 `abort`），也不等读返回。lane controller 在 done 之后
  继续运行，下一个 CNM 命令就算出错误结果，而且不报错
  （watchdog 种子 1：下一个 0x21 结果 `0xffffff8c`，预期 `0xffffffd9`）。
- 其他引擎残留的读响应会送到已经空闲的引擎。如果紧接着启动新命令，可能被
  当作新命令的数据。
- 复现：`make run TEST=ccl_watchdog_test SEED=1`。

**F2：0x52 GEMV K-fold 在 M>4 且 N>16 时，第二个及之后的列 tile 结果错误。**
SPEC 允许 `1<=M<=16`，以及宽输出 `N=32,48,...,256`；RTL 也接受这些形状
（不报 `ERR_CONFIG`），但输出列 16 以后全部不对。

- M≤4（只有一个行 tile）或 N≤16（只有一个列 tile）时都正确。
- 关掉 `ENABLE_MATRIX_B_CACHE` 结果不变，所以不是 GEMM B cache 的问题。
- 根因：M>4 时 GEMV 在多个行 tile 之间保留一个 B panel，但 panel 条目没有列 tile
  标记，列 tile 前进时也不失效，只在单个 panel（N≤16）时才正确。修复：M>4 只在
  N≤16 时启用这个 cache，宽 N 每个 tile 重新读 B（`gemv_b_cache_allowed`）。
- 之前的测试只覆盖了宽 N 配 M=1（top smoke），以及 M≤16 配 N≤16（block 测试），
  这个组合从没测过。
- 复现：`make run TEST=ccl_directed_test KNOBS="+CCL_OP=52 +CCL_M=5 +CCL_N=32 +CCL_K=16"`。

**F3：SFU stream path 在最后一笔写被保护错误拒绝时报 done 且 error=0。**
`ai_tensor_sfu_stream.v` 在 `wr_fire && wr_last_r` 的同一周期转入 `P_FINISH`，
而同一周期的 `spad_protection_error` 只锁进 `error_pending_r`；`P_FINISH` 无条件报
`error=0`。结果写没有落地，却报成功。len=1 时只有一笔写，最容易碰到。

- 修复：`P_FINISH` 报 `error <= error_pending_r`，有错时 `error_code <= pending_error_r`。
- 复现（修复前）：`make run TEST=ccl_mixed_test SEED=4`（0x35，len=1，dst 保护错误，
  预期 code 6，实际 error=0）；种子 8、9 同类。

**F4：KV QK-compatible append（`flags=8'h02`）执行中途读的是未锁存的 `flags`。**
`ai_kv_cache_engine.v` 的 `ST_SCATTER_SRC_REQ` 地址选择和 `ST_SCATTER_SRC_WAIT`
分支用的是组合信号 `qk_compat_append = (flags == 8'h02)`，而 `flags` 只在 start
周期有效。别的引擎 launch 改了 `launch_flags` 后，命令从 QK 路径掉进 byte-scatter
路径，写到错误地址，不报错。TP13 的字段打乱以前没有覆盖 append 模式。

- 修复：start 时锁存 `qk_mode_r`，执行中只用它。
- 复现（修复前）：`make run TEST=ccl_kv_append_test SEED=2`。

**验证环境自身的问题（已修正）：**

- M1：共享 golden model `fp16_to_fp32_exact` 的 subnormal 起始指数用了 127−14，
  应为 127−15，subnormal 值被放大 2 倍。RTL 正确（`f × 2^-24`）。
- M2：GEMM accumulate（0x30/0x31 `flags[7]`）以前在 golden model 里直接跳过
  （`MATRIX_ACCUMULATE_MODE_DEFERRED`），现在按 SPEC 预测。
- M3：KV append 两种模式以前按 legacy 拷贝预测（`flags` 被忽略），现在单独建模。
- M4：0x53 线性输出（`aux0[7]`）N=4 时，golden model 把各行的 4 个字节连续打包（行地址 `dst + 4r`），
  element count 按 M·N/4。NPU v2 SPEC §3.2 规定每行写一条 128 bit line（`dst + 16r`），N=4 时
  低 32 bit 是这一行、高 96 bit 写 0；RTL 符合 SPEC，element count 是每行 4 个字（4M）。N=16 两者相同，
  所以以前的测试没有发现。golden 已按 SPEC 改（TP36 发现）。
- M5：golden model 的 0x52 没有 SPEC 形状合同检查（1≤M≤16，N≤16 或 N=32、48…256），非法 N（如 57）
  照算并预期成功；RTL 按合同报 `ERR_CONFIG`。golden 已补合同检查（TP36 随机形状发现）。

**F5：SFU legacy 状态机被终止时不等共享除法器/开方单元空闲。**
`ai_tensor_sfu_core.v` 的 `ST_ERROR`（watchdog、abort、SPAD 故障）只等读 drain
（main/research 上连读都不等，见 F1），而 `ai_unsigned_divider`/`ai_integer_sqrt`
在忙时忽略 `start`，也没有 abort。被终止的命令留下一个仍在运行的除法；下一条
SFU 命令的 `div_start` 被忽略，拿到上一条命令的商：要么误报 `ERR_NUMERIC`，
要么结果悄悄算错。stream path 的 `P_DRAIN` 已经等 div/sqrt，legacy 漏了。

- 修复：`l_div_busy_r`/`l_sqrt_busy_r` 跟踪 legacy 发起的除法/开方，`ST_ERROR`
  在两者空闲后才完成。
- 复现（修复前）：`make run TEST=ccl_sfu_wd_sweep_test SEED=1`（LayerNorm limit=57：
  合法数据报 code 8；另有 27 次命令因拿到旧商而比 limit 更早完成）。

**F6（2026-12-09 已定：写入 SPEC，RTL 不改）：GEMM accumulate 的完成 `result` 字是累加前的值。**
`ai_tensor_matrix_core.v` 的 `st_write_std_commit` 在 accumulate 模式下写入
`acc_sum3`（`C_old + R`），但 `result` 取 `write_result3`（`R`）。其他所有命令的
`result` 都是最后写出的那个字，SPEC 也说 accumulate GEMM 与 “GEMM + RESIDUAL”
逐位等价（RESIDUAL 的 `result` 是和）。SPEC 对 accumulate 的 `result` 字没有规定。

- 影响：只影响完成项 word2，写入 SPAD 的数据正确。
- 原处理：TP31 单独计数（`f6_accumulate_result`），报 warning，不算失败。2026-12-09 起
  golden model 按 SPEC 预期 `R`，scoreboard 严格检查，计数器已删除。
- 复现：`make run TEST=ccl_opcode_test SEED=1`（3 次，均为 0x31 `flags[7]`）。

**O1（观察项，建议写入 SPEC）：watchdog limit 的边界各引擎不同。** Cluster SPEC
只写了 `watchdog_limit`“按 Engine 实际逻辑解释”。TP32 测出：limit=W 时，
scalar、CNM、Matrix、Conv、KV 允许 W 个 busy 周期（`cycle_count == W` 的那个周期
正常完成）；FP 的 `ST_WRITE`（2 个周期）和 SFU stream 的 `P_FINISH`（1 个周期）
不检查 watchdog，所以 FP 可以到 W+2、SFU 可以到 W+1 才正常完成。这两段是有意
设计的（最后写回不可打断，FP 的 `ST_WRITE` 有形式证明），不是错误。

- 现在的处理：scoreboard 按这个语义判断，`cycle_count ≤ W + 尾段` 的干净完成
  改按 golden 检查（`CCL_WD_SUMMARY engine-cycles`，每个种子 10 次）；`cycle_count`
  本身由 TP31 用 bench 时钟限定上界。
- 建议：SPEC 写明 “limit=W 允许 W 个 busy 周期；最后写回阶段不检查 watchdog”。
- 2026-12-09 已写入 `COMPUTE_CLUSTER_SPEC_ZH.md` REQ-CL-029。400 MHz RTL（11c80ece）在 FP 乘法后
  加了一级寄存器，`ST_WRITE` 先等最后一个乘积进入累加器，所以 FP 尾段是 3 个周期（main 上是 2）。
  集成分支第一次回归（int1）的 `ccl_err_sweep_test` 两个种子因此失败（wd=26，cycles=29）。scoreboard
  的 FP 尾段改为 3；abort 落在尾段内同样不生效，abort 后干净完成的窗口取 max(2, 尾段)。

**O2（观察项，需要 SPEC 决定）：跨周期错误的最终原因各引擎不同。** SPEC §4.2.2 只规定同一采样沿
的优先级；“先采到的错误保持为最终原因”只对 Mixed FP 写明。TP35 测出（每个种子相同，TP35 是确定性扫描）：

| 引擎 | 先出现 | 后出现 | 最终码 | RTL 原因 |
|---|---|---|---|---|
| Scalar | protection | abort / watchdog | 3 / 4 | 接收时只记下 `read_protection_error_r`，等被拒绝的读回响应（2 个周期后）才报错；这段时间里 abort/watchdog 分支（只排除 `ST_ERROR`）先进入 `ST_ERROR` |
| CNM | protection 或 parity | abort / watchdog | 3 / 4 | lane 错误经 lane controller 延迟后才在 `ST_WAIT_LOCAL` 由 `any_local_error` 看到；在此之前 abort/watchdog 分支先转入 `ST_DRAIN` |
| SFU | protection 或 parity | abort / watchdog | 3 / 4 | stream 的统一终止锁存：`pending_error_r <= abort ? ERR_ABORT : watchdog ? ERR_WATCHDOG : pending_error_r` |
| Matrix | abort / watchdog | parity（在途读的响应） | 5 | `ST_ERROR_DRAIN` 期间 `banked_request_fault`/`banked_response_fault` 分支不排除 `ST_ERROR_DRAIN`，改写 `error_code` |
| Mixed FP、Conv、KV | 任一 | 任一 | 先出现的 | 符合“先采到的保持” |

- 不影响结果数据：late write 0、错误前缀 0 错、early done 0；只影响 completion 里的原因码。
- 方向也不一致：Scalar/CNM/SFU 是后来的 abort/watchdog 覆盖先出现的 SPAD 错误，Matrix 反过来，是
  后来的 parity 覆盖先出现的 abort/watchdog（软件 abort 之后可能收到 PARITY）。
- **处理（2026-12-09）：** Matrix 改成先采到的错误保持：`ai_tensor_matrix_core.v` 的 protection/parity
  分支（及镜像 `main_fault_trap`）只在不处于 `ST_ERROR`/`ST_ERROR_DRAIN` 时生效，在途响应只 drain。
  TP35 重跑 Matrix 跨周期 22/22 先到者保持，tb 对 Matrix 改为严格检查。Scalar/CNM/SFU 的行为写入
  `COMPUTE_CLUSTER_SPEC_ZH.md` §4.2.2 说明（跨周期原因实现相关，软件不得依赖），RTL 暂不改。
- 原建议二选一：(a) SPEC 把“先采到的错误保持”推广到所有引擎（以引擎 SPAD 端口上的错误出现时刻为准），Scalar、CNM、SFU、Matrix 都要改 RTL；其中 Scalar/CNM 要在接收/响应当拍锁存原因，改动比 Matrix（错误分支排除 `ST_ERROR_DRAIN`）大；
  (b) SPEC 写明跨周期原因由各引擎实现决定，并列出上表。现在 tb 只统计（`CCL_PRIO2_SUMMARY`、
  `CCL_PRIO2_OTHER`），不判失败；FP 严格检查。

**F7：SFU stream path 终止时如果同周期除法/开方完成，引擎永久 busy。**
`ai_tensor_sfu_stream.v` 在 abort、watchdog 或 pending SPAD 错误时，在 phase
`case` 之前直接转入 `P_DRAIN`。同一周期的 `div_done`/`sqrt_done` 本来由 phase
分支清掉 `div_wait_r`/`sqrt_wait_r`，这时分支不执行，脉冲丢失。`P_DRAIN` 要等两者
清零才完成，而且不再响应 abort/watchdog，所以引擎一直 busy，只有复位能恢复。
在全芯片中表现为命令挂死，CPLQ 不再前进。

- 修复：转入 `P_DRAIN` 的那个周期也消费当拍的 done（4 行）。main 上同样有这个问题。
  F1–F5、F7 的修复已进入 research（db46a43f、c8338ac4、d6ac2125、ab25e730）和
  `nmaforge-v1.7.2-400mhz`。
- 发现方式：TP32 LayerNorm 变体，abort 在 launch 后第 49 个周期，正好落在
  `P_LN_MEAN` 除法完成的周期；48 和 50 都正常。随机测试要碰到这一个周期很难。
- 复现（修复前）：`make run TEST=ccl_err_sweep_test SEED=1 KNOBS="+CCL_SWEEP_REPRO=4,1,49,0"`
  （driver 报 `op 0x38 did not finish`）。

**F8：0x52 B bulk fill 在 dst 4 字节对齐、非 16 字节对齐时，第二个及之后的 panel 结果错误。**
M=1、N>16、不带 bias 的 0x52 走 B bulk fill（stream 模式），panel 之间由 `ST_GEMV_B_FILL` 推进
（等读 drain、清 `gemv_b_panel_cached_r`、kick 下一个 panel 的第一组 B）。dst 16 字节对齐时最后一次
写走 line store，`gemv_cached_last_write` 直接交给 `ST_GEMV_B_FILL`；dst 只 4 字节对齐时写回走
32 bit 回退路径，经 `ST_NEXT` 结束 panel。`ST_NEXT` 自己推进 `col_tile_r`，但不清
`gemv_b_panel_cached_r`、不设 `gemv_panel_advance_pending_r`，下一个 panel 命中上一个 panel 的
B cache，列 16 以后全部算错，不报错。SPEC 对 0x52 的 dst 只要求字对齐，所以产品可以碰到。

- 修复：`ST_NEXT` 在 stream bulk fill 且还有下一个 panel 时，和 `gemv_cached_last_write` 一样设
  `gemv_panel_advance_pending_r`、转入 `ST_GEMV_B_FILL`，由它推进 panel。
- 之前 0x52 宽 N 只配 16 字节对齐的 dst 测过（top smoke 和 TP11），`ST_NEXT->ST_GEMV_B_FILL` 从没覆盖。
- 复现（修复前）：`make run TEST=ccl_fsm_close_test SEED=1`（0x52 M=1 N=32/48/64，dst=+0xC004，
  每个种子 300–540 个 mismatch，从 `dst+0x40` 开始）。

**F9：Matrix 字模式 bias 读出错时不等在途的读就报 done。** bias 基址非 16 字节对齐（或列数不是
4 的倍数）时，bias 走字端口逐字读。`ST_BIAS_REQ` 的 protection 错误和 `ST_BIAS_WAIT` 的 parity 错误
直接进 `ST_ERROR`，一个周期后报 done，不等 banked prefetch 的读；被拒绝的 bias 读本身也还会回一个
响应（`ai_compute_spad_mux` 对每个被接收的读都回响应）。abort/watchdog 落在字模式 bias 读期间时，
`ST_ERROR_DRAIN` 也只等 banked FIFO，不等这个字读。残留响应会送到已经空闲（或已开始下一条命令）的引擎。

- 修复：这两处改进 `ST_ERROR_DRAIN`；新增 `bias_word_rd_pending_r`（字端口 bias 读被接收时置 1，
  响应返回时清 0），`ST_ERROR_DRAIN` 等 banked FIFO 和它都清空。
- 复现（修复前）：`make run TEST=ccl_fsm_close_test SEED=2`（`CCL_EARLY_DONE`：0x30 bias@+0x8004，
  code 6，1 个读在途）。
- Matrix block TB（`tb_ai_tensor_matrix_core_random.sv`）以前对被拒绝的读不回响应，和产品不一致；
  修复后这个 TB 会卡在 `ST_ERROR_DRAIN`。已改成和 `ai_compute_spad_mux` 一样回响应（数据为 0）。
