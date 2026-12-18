# NMAForge 架构说明

**状态：按 2026-12-18 V1.10 (`7bad77d1` / `asic_product`) RTL 层次核对。** 产品参数、filelist、源码 commit 与工具状态以
[产品基线](../PRODUCT_BASELINE.md)为准。Compute Cluster 六引擎微架构详解见 [COMPUTE_CLUSTER.md](COMPUTE_CLUSTER.md)。本文说明已接入 `ai_accel_top` 的模块所有权与数据流；
验证收敛、PPA、后布局和板级状态分别以文末链接的专题报告为准。

## 1. 项目范围

NMAForge 是单时钟、可综合的全数字 AI 近存加速器 IP：控制面为 AXI-Lite，
数据主接口为 128-bit AXI4。权威顶层为 `rtl/top/ai_accel_top.v`；可综合 RTL
分别位于 `rtl/control`、`rtl/dma`、`rtl/memory` 与 `rtl/compute`。

它先将 tile、权重和激活搬入靠近计算单元的四 bank scratchpad，再进行 INT8/定点运算，
以减少 DDR 往返。这里的 CNM 是全数字 Compute-Near-Memory：不修改 SRAM bit-cell、
bit-line 或 sense amplifier，不是模拟 CIM/PIM。

### 1.1 产品顶层与实验顶层

| 顶层 / 路径 | 定位 |
|---|---|
| `ai_accel_top` | 唯一产品顶层：单 `aclk`/`aresetn`，默认 512 KiB SPAD、16×16 INT8 阵列、启用 CNM。 |
| `rtl/control/cdc/ai_accel_dual_clock_command_path.v`、`ai_accel_dual_clock_shell.v` | 双时钟实验路径。文件在 source list 中，但 `ai_accel_top` 不例化；其 CDC/RDC 结果不代表产品顶层。 |
| `+define+NMAFORGE_ENABLE_MEMORY_FABRIC` | 备用 SPAD 连线，默认关闭，仅用于等价性研究。 |
| `rtl/research/` | 研究 RTL，不在产品 filelist 中。 |

`ai_accel_top` 的 128/256 KiB SPAD、`ENABLE_CNM=0` 和 32/64-beat burst 是合法的参数化备选，
不是默认产品配置；ASIC 综合配置（`asic/run.sh` 默认参数）使用 `ENABLE_CNM=0`、
`ENABLE_MATRIX_B_CACHE=0` 和 32-beat burst；`ARRAY_SIZE=4/8` 只用于 block 级 Matrix 实验，产品层次未向上暴露该参数。

## 2. 模块所有权与命令流

```text
CPU -- AXI-Lite --> axi_lite_reg_if --> ai_accel_regs
                                        │配置/doorbell/status/IRQ
                                        ▼
                       ai_parallel_compute_dispatcher
                        普通 CMDQ 多引擎派发/有序退休
                           ┌────────────┴────────────┐
                ai_command_processor          completion writer
                direct/tile/宏子任务
                           │                         │
DDR <== 128-bit AXI4 ==> ai_axi128_dma <==> ai_spad_arbiter <==> ai_scratchpad
                                                  │唯一调度入口       │4 bank × 128 KiB
                                                  ▼                   ▼
                               INT8 / CNM / Matrix / SFU / Conv / KV-cache
```

- `ai_accel_regs` 只保存配置、产生控制脉冲、记录 sticky status/IRQ；不推进队列指针。
- `axi_lite_reg_if` 是纯协议适配层：它分别锁存 AXI-Lite AW 与 W，只有两个 sticky flag
  均已置位的**下一时钟周期**才向 `ai_accel_regs` 发内部写请求。这个额外控制周期避免
  AW/W 同拍或不同拍到达时的压缩状态转移，不改变软件 ABI 或数据面性能。
- 普通 compute CMDQ 由 `ai_parallel_compute_dispatcher` 管理 `CMDQ_HEAD`、描述符校验、
  跨引擎派发及按提交顺序退休；每个引擎最多一个在途任务。`ai_command_processor` 仍管理
  direct/tile 模式，并在普通任务排空后接管宏 descriptor 的串行子任务。软件发布 `CMDQ_TAIL`，
  消费 completion 后推进 `CPLQ_HEAD`。
- 队列 DMA（Round 37）：`ai_dma_queue_engine` 是调度器的 engine 7，执行 CMDQ opcode `0x60`
  `DMA_COPY`。它锁存描述符，在 `ai_axi128_dma` 空闲时经 `ai_accel_dma_request_mux` 发出一次
  start（优先级 tile > 队列 DMA > 寄存器 DMA），完成后像计算引擎一样回报 done/error。产品 top
  的在途记录 FIFO 为 32 项；`CMD_CTRL[1]` 打开“完成即发事件”，使后续计算只等待真正的数据依赖，
  不被排在前面的长 DMA 的顺序退休阻塞。DMA 仍经 `ai_spad_arbiter` 的 DMA 客户端访问 SPAD。
- INT4 展开加载（Round 38）：`ai_axi128_dma` 在 `expand_i4`（只来自队列 DMA 的 `0x60 flags[1]`）
  下照常按源 word 规划 AXI 突发，排空 slot 时每个数据拍写两行 SPAD，shift 拍原地留在 slot
  缓冲里供本 super-block 的数据拍查表，不写 SPAD。DDR 字节数减半，SPAD 填充速率与 INT8 相当。
- GEMM 累加尾部（Round 38）：`ai_tensor_matrix_core` 在 `0x30/0x31 flags[7]` 下于 `ST_WRITE`
  先用 banked 读口读出旧的输出行（读元数据 FIFO 用第 69 位标记，响应不进入 A/B 缓冲），
  再把 `sat32(旧值 + 结果)` 整行写回。注意力各 head 的输出投影与 FFN 各分块的 `fc2`
  因此直接累加进 ACC/X，省掉中间的 PART 写回和 RESIDUAL 命令。
- GEMM 读流水（Round 39，ABI 不变）：`ai_tensor_matrix_core` 的 bias 若 16 字节对齐且该列块
  列数为 4 的倍数，就经 banked 读口按整行读取（元数据第 70 位标记），不再逐字走标量口；
  其余情况保留标量路径。`ENABLE_GEMM_OPERAND_STAGE=1` 时，普通 GEMM（非 GEMV、非 tile
  forwarding）在每个 K 组的 lane 0 进入阵列时把该组 A/B 共 32 个字拷入暂存寄存器，lane 1–3
  从暂存取数，所以读缓冲在 MAC 开始时就空出来；每个缓冲单独计数在途读，预取在上一组仍在排空时
  就发出下一组（K 组 g 固定在缓冲 g%2）。M=4 的 decode GEMM 每个 K 组约 5 周期（原约 8.5）。
- VCS 行为级 scratchpad（Round 39 修正）：line 读改为与其他端口及 XPM `READ_LATENCY=2`
  一致的两级寄存。原先只有一级，若紧随其后一拍有另一笔 line 访问，仲裁器两拍后返回给读者的
  数据会被覆盖（只影响 `+define+VCS` 仿真模型，FPGA XPM 路径本来就是两级）。
- 多引擎通过 `ai_compute_spad_mux` 汇入 `ai_spad_arbiter` 的单一 core 客户端。仲裁保持
  请求和响应归属，但不建立跨 descriptor 的数据依赖；软件要避免可能并发任务的 SPAD 读写冲突。
- `ai_spad_arbiter` 是 scheduler-side scratchpad 的唯一拥有者。descriptor/completion
  保持控制面优先；scalar/line/banked compute 与 DMA 在数据面 round-robin；禁止顶层 bypass mux。
  BF16/FP16 dot 共用现有 arbiter-owned 32-bit core SPAD 口，不增加 scratchpad bypass。
- Matrix 单行 banked read 与 CNM 四 lane 请求共用 banked 轮询时隙，但 response tag 分别为
  `3` / `5`；`banked_rsp_valid` 只送 Matrix，`cnm_rsp_valid[3:0]` 只送 CNM。该分离避免两个
  Engine 并发时 Matrix 把 CNM 响应误认为自己的读数据，不增加 SPAD 端口或改变 ABI。
- Matrix controller 默认按序最多保留 8 笔已接受的 banked read metadata；每个 response 依据 A/B、
  K group、4×4 group 和地址回写到对应 operand buffer。无 response ready/ID，故该路径依赖 SPAD
  response 保序；fault 时停止新请求并 drain 已接受响应。
- `ai_completion_writer` 必须先提交四个 32-bit completion word，才能发布新的 `CPLQ_TAIL`。
- `ai_desc_fetch` 读取片上描述符，`axi_desc_fetch` 读取外部描述符；命令期间来源固定。

### 2.1 完整系统级数据流图

下面这张图把控制面、数据面、scratchpad 仲裁、四 bank CNM 和其他计算引擎放在同一张图中：

```text
                                      ┌──────────────────────────────┐
                                      │             CPU/SoC            │
                                      │  AXI-Lite 配置 / DMA 描述符 / IRQ │
                                      └──────────────┬───────────────┘
                                                     │
                                      ┌──────────────▼───────────────┐
                                      │       AXI-Lite Register IF     │
                                      │ ai_accel_regs: CTRL/STATUS/IRQ │
                                      │ CMDQ/CPLQ/DMA/PERF/PROTECTION │
                                      └──────────────┬───────────────┘
                                                     │ doorbell / status
                                      ┌──────────────▼───────────────┐
                                      │ ai_parallel_compute_dispatcher │
                                      │ CMDQ issue / per-engine slots  │
                                      │ ordered retirement / abort     │
                                      └───────┬──────────┬─────────────┘
                                              │          │
                         ┌────────────────────▼──┐  ┌──▼──────────────────┐
                         │ ai_desc_fetch          │  │ ai_completion_writer │
                         │ SPAD descriptor source │  │ 4 words then tail    │
                         └────────────┬───────────┘  └──────────┬───────────┘
                                      │                          │
┌──────────────────────┐     ┌───────▼──────────────────────────▼───────┐     ┌──────────────────┐
│ DDR / external memory│◄───►│          ai_axi128_dma (AXI4 master)       │◄───►│ axi_desc_fetch   │
│ 1D/2D/gather/tile    │     │ 64-bit addr / 16-beat / 4KiB split / RID  │     │ external desc     │
└──────────────────────┘     └───────────────────────┬──────────────────┘     └──────────────────┘
                                                      │ DMA SPAD requests
                                      ┌───────────────▼────────────────┐
                                      │       ai_spad_arbiter           │
                                      │ sole scheduler admission point │
                                      │ control priority + data RR     │
                                      └──────┬──────────┬───────────────┘
                                             │ scheduler │ banked lane path
                                             │ port      │ valid/ready/mask
                              ┌──────────────▼───┐  ┌──▼──────────────────────────────┐
                              │  ai_scratchpad    │  │      ai_banked_cnm_core         │
                              │ host/debug port   │  │ 4 × Local Controller + Local PE │
                              │ 128-bit line path │  └──┬──────────┬──────────┬────────┘
                              └──┬──────┬──────┬──┘     │          │          │
                                 │      │      │        │          │          │
                         ┌───────▼┐ ┌──▼────┐ ┌▼───────┐ ┌▼───────┐ ┌▼───────┐ ┌▼───────┐
                         │ SRAM B0│ │SRAM B1│ │SRAM B2 │ │SRAM B3 │ │ LC/PE0 │ │ LC/PE1 │ ...
                         │128 KiB │ │128 KiB│ │128 KiB │ │128 KiB │ │local_acc│ │local_acc│
                         └───────┬┘ └──┬────┘ └──┬─────┘ └──┬─────┘ └────────┘ └────────┘
                                 └─────┴─────────┴─────────┴──────────────┐
                                                                         │ 4 partial sums
                                                            ┌────────────▼───────────┐
                                                            │       Global Reducer    │
                                                            │ sum/quantize/writeback  │
                                                            └────────────┬───────────┘
                                                                         │
             ┌───────────────────────────────┬───────────────────────────┼────────────────────┐
             │                               │                           │                    │
      ┌──────▼──────┐                 ┌──────▼──────┐               ┌────▼─────┐      ┌─────▼─────┐
      │ INT8 VDOT/  │                 │ 16×16 Matrix│               │ SFU      │      │ Conv/KV   │
      │ GEMV / CNM  │                 │ GEMM / A3.1 │               │ Softmax/ │      │ linebuffer│
      │ A1/A2.2     │                 │ QKV/FFN      │               │ Norm     │      │ cache     │
      └─────────────┘                 └─────────────┘               └──────────┘      └───────────┘
                                                                         │
                                                            ┌────────────▼───────────┐
                                                            │ SPAD writeback / CPLQ   │
                                                            │ result + events + error  │
                                                            └────────────────────────┘
```

图中需要特别区分两条路径：DMA/标量/line 计算走 `ai_spad_arbiter` 的 scheduler port；
CNM 使用同一个 scratchpad 资源和唯一 admission 规则，但在被接纳后保留四条 bank lane 的
地址、请求和响应状态。Global Reducer 只接收输出边界的 local sum，不接收每个 K-group 的全部中间 partial sum。

## 3. 数字 CNM bank-local 数据路径

对 opcode `0x20/0x21`，`ai_banked_cnm_core` 实例化四个独立的
`ai_bank_local_controller`。每个 bank 拥有地址发生器、A/B 请求和 response-valid lane、
A ping-pong buffer、64-bit local accumulator、Local PE 与事件计数器；partial sum 只在输出边界
送入 Global Reducer。

```text
SRAM bank0 <-> LC0 + PE0 ---> local_acc0 --\
SRAM bank1 <-> LC1 + PE1 ---> local_acc1 ---+--> Global Reducer --> writeback
SRAM bank2 <-> LC2 + PE2 ---> local_acc2 ---+
SRAM bank3 <-> LC3 + PE3 ---> local_acc3 --/
```

A2.2 定向 VCS 已通过：`result=32`、`cycles=13`、`local_acc=12`、`global_reduce=1`、
`reads=24`、`prefetch=8`、`compute=12`、`rsp_wait=0`。CNM admission 支持四条 bank lane
地址/mask；不同 client 之间的细粒度 bank-level arbitration 尚未实现，不能宣称任意访问都无冲突。

A3.1（历史阶段名，早于 16×16 阵列）在 4×4 GEMM tile 中加入 operand 复用和 B response 预取，适合 GEMM、Q/K/V projection、
attention 矩阵乘和 FFN；N=1 VDOT/GEMV 仍优先走 A2。

## 4. 存储和 DMA

产品默认使用四个逻辑 bank、每 bank 128 KiB、总容量 512 KiB 的 scratchpad（可参数化为 128/256 KiB），提供 host/debug port、一个
arbiter-owned scheduler port，以及 scalar/banked/128-bit line 操作。VCS 使用 `+define+VCS`
行为 RAM；Vivado 使用 XPM；ASIC 综合（`asic/`）通过 `ai_sram_1rw` wrapper 映射到单端口 SRAM macro
（全 top 共 38 个，含 SFU operand cache），`asic/syn/tb/run_spad_checks.sh` 对比 wrapper 与参考 RTL；
结果见 [TSMC28 综合报告](../verification/TSMC28_SYNTHESIS_REPORT.md)。更早的 32-macro 私有 adapter 已退役（见
[历史审计](../archive/verification_history/OLD_VS_NEW_SYNTHESIS_AUDIT_2026-11-07.md)）。

`ai_axi128_dma` 是唯一活动 DMA 实现：支持 64-bit 地址、1D/2D/gather/tile、最大 `DMA_MAX_BURST_BEATS`（默认 16，ASIC 配置 32）beat burst、
4 KiB boundary split、最多四个 tagged read outstanding、ID-aware response 和 abort drain。
应表述为“带 ID 响应关联的 tagged multi-outstanding DMA”；系统级任意乱序和长期压力仍需 UVM/实板证据。

## 5. 计算和 ABI

描述符 ABI 支持 scalar/banked INT8 VDOT、GEMV、GEMM、tensor GEMM/batched GEMM（4×4 tile-major 数据布局）、
`0x50 BF16_DOT_ACC_FP32`、`0x51 FP16_DOT_ACC_FP32`、requant、GELU、SiLU、residual、LayerNorm/RMSNorm、
Softmax/causal Softmax、Conv3x3 line-buffer 和 KV-cache primitive。A9/ABI v7.3
定义 `0x50` BF16 点积；A10/ABI v7.4 保留 `0x50` 并增加 `0x51` FP16 点积，均沿用
既有 64-byte descriptor 布局，validator 检查命令字段约束。两个格式经唯一
arbiter-owned 32-bit core SPAD 口按 A word、B word 顺序读取 packed operands。端口每周期
至多呈现一个新请求，但利用两个 operand-pair buffer 可保持最多两笔已接受且尚未返回的
scratchpad 读请求；响应按请求顺序归属，不支持无序响应。每个有效元素的 FP32 乘积按递增序号进入
非融合 FP32 累加，最后将一个 32-bit FP32 word 写回 descriptor 指定的目的地址。
它们复用既有 `ai_command_processor` 命令生命周期和 `ai_completion_writer` 完成提交
路径，不新增 scratchpad bypass，也不改变 completion ABI。

Matrix descriptor 仍使用 4×4 tile-major SPAD 布局和原有 ABI；`ai_tensor_matrix_core`
默认实例化 `ai_tensor_matrix_array` 的 `ARRAY_SIZE=16` 配置。controller 从真实 banked SPAD
接口收集 4×4 子块，组成最多 16×16 的宏 tile，超过宏 tile 尺寸时遍历 M/N tile；16×16 和
32×16（跨宏 tile）已通过 block-level 独立 Golden。4×4/8×8/16×16 物理 array 参数也有统一
VCS benchmark。Matrix banked reader 默认以最多 8 笔有序 metadata FIFO 记录 A/B、tile group、K group
和完整请求地址；fault 时停发并排空响应。Inactive operand buffer 可在当前 K group MAC 期间接收
下一 K group 的 A/B 预取，只有全部响应收齐才允许切换消费。当前配置还可将 K≤64 的 A tile
缓存在 Matrix core 内，并在相邻 N macro tile 复用；更长 K 绕过缓存。固定一拍 behavioral SPAD
的 16×16×K32 从 357 降到 242 cycles（有序读流水）；启用 A-tile cache 后，16×32×K32 为
417 cycles、32×32×K64 为 1187 cycles。Round 32 增加 4 KiB command-local GEMM B-tile reuse cache，
并扩展 `0x52` GEMV 到 N=16..256 的 16 列面板映射；读响应仍按序通过同一 Matrix banked port，
不改变 scratchpad 仲裁归属。上述是 VCS behavioral memory 数据，不是 macro 时序或 PPA。
FSM/code-coverage closure 和 DC/PPA 仍开放。实现与证据见[Compute Cluster
升级路线](../compute_cluster/COMPUTE_CLUSTER_UPGRADE_ROADMAP_ZH.md)。

ABI v7.2 增加 PACK_I8；`0x36` 的 descriptor flag bit 5 现可在硬件中把 Requant 输出写成
Matrix A 的 4×4 tile-major 顺序，避免主机搬运中间张量。现有 `sw/tools/cimforge_mapper.py` 可用 PACK_I8 形成
Transformer 微型命令链：

```text
Q/K/V -> QK^T -> causal/row Softmax -> AV -> projection
      -> residual + norm -> FFN -> residual + norm
```

这是 primitive-composed 的 Transformer 微型命令链，不是生产级融合 MHA/decoder 或完整软件框架。

## 6. 验证与实现状态入口

模块实例关系、接口所有权和数据流以本文及当前 RTL 为准。各计算引擎的
功能测试、形式结果和原始 DUT 覆盖率见[compute-engine 状态页](../verification/COMPUTE_ENGINE_STATUS.md)；
A10 需求追踪与剩余验证项见 [A10 RTM](../verification/A10_DV_RTM.md)。

静态分析限制见 [STATIC_ANALYSIS_REPORT.md](../verification/STATIC_ANALYSIS_REPORT.md)
和 [`dv/spyglass/LINT_TRIAGE.md`](../../dv/spyglass/LINT_TRIAGE.md)。商用 28 nm
pre-layout 结果见 [TSMC28_SYNTHESIS_REPORT.md](../verification/TSMC28_SYNTHESIS_REPORT.md)。
这些报告分别说明工具版本、约束、结果边界和未闭合项；架构说明不复制易过期的
逐次 coverage、seed 或 PPA 数字。

## 7. 全部电路模块
| 分类 | 模块 | 是否在主功能路径 | 作用 |
|---|---|---:|---|
| 顶层 | `ai_accel_top` | 是 | 把 AXI、寄存器、命令、DMA、SRAM、计算核和 IRQ 接起来。 |
| AXI-Lite | `axi_lite_reg_if` | 是 | AXI4-Lite 五通道协议适配，转换成内部寄存器读写请求。 |
| 寄存器 | `ai_accel_regs` | 是 | 保存软件配置，生成 `submit`、`abort`、DMA start 等脉冲，回报状态、性能计数器和 IRQ。 |
| 调度 | `ai_parallel_compute_dispatcher` | 是 | 普通 compute CMDQ 指针所有者；七个计算引擎加队列 DMA（engine 7）各最多一个在途任务，维护任务归属并按 CMDQ 顺序退休。 |
| 队列 DMA | `ai_dma_queue_engine` | 是 | CMDQ opcode `0x60` 的执行者：把描述符转成一次 `ai_axi128_dma` 传输并产生普通 completion。 |
| 串行命令控制 | `ai_command_processor` | 是 | 管理 direct/tile 命令，接收普通队列排空后的宏 descriptor handoff，并串行执行宏子任务。 |
| Compute SPAD 子仲裁 | `ai_compute_spad_mux` | 是 | 将七个计算引擎的请求轮转映射到唯一 scheduler core-SPAD 客户端，并归还各自响应。 |
| 片上 descriptor | `ai_desc_fetch` | 是 | 从 scratchpad 读取 64B descriptor。 |
| 外部 descriptor | `axi_desc_fetch` | 是 | 从 DDR 读取外部 descriptor，使用 AXI4 读通道。 |
| completion | `ai_completion_writer` | 是 | 向 CPLQ 连续写 4 个 32-bit word，写完后才能推进 `CPLQ_TAIL`。 |
| 计数器 | `ai_perf_monitor` | 是 | 统计 DMA 字节数、AR/AW 数、stall、outstanding 高水位、矩阵 MAC 周期等。 |
| tile 调度 | `ai_tile_pipeline` | 是，作为命令处理器子模块 | 管理 ping-pong tile 的 load / compute / store 重叠流程。 |
| DMA | `ai_axi128_dma` | 是 | 128-bit AXI4 主机 DMA；支持 1D、2D、gather、最大 16-beat burst（ASIC 配置 32）、4 KiB 切分、最多 4 笔 tagged read outstanding。 |
| 仲裁 | `ai_spad_arbiter` | 是 | scratchpad 的唯一调度入口；descriptor/completion 高优先级，计算/DMA 数据面轮询。 |
| SRAM | `ai_scratchpad` | 是 | 默认 512 KiB（4 × 128 KiB）、可选 128/256 KiB 的 4 bank SRAM；支持 32-bit 单字、128-bit line、四 lane banked/CNM 读取。 |
| 保护 | `ai_spad_protection` | 是，实例化多次 | 检查 host、compute、line、banked、completion 的地址是否越界或权限冲突。 |
| 标量 INT8 核 | `ai_int8_compute_core` | 是 | 普通 INT8 VDOT、GEMV、GEMM tile、Conv1x1 等标量/基础计算控制。 |
| CNM 核 | `ai_banked_cnm_core` | 是 | opcode `0x20/0x21` 的四 bank CNM VDOT/GEMV 顶层。 |
| Local Controller | `ai_bank_local_controller` | 是，CNM 内 4 个实例 | 每个 bank 自己产生地址、等待读响应、预取、双缓冲、局部累加。 |
| Local PE | `ai_bank_pe` | 是，CNM/基线核子模块 | 一个 32-bit packed INT8 dot4 乘加单元。 |
| 混合精度点积核 | `ai_mixed_precision_dot_fp32_core` | 是 | `0x50` BF16 与 `0x51` FP16 共享控制、arbiter-owned 32-bit core SPAD 口和 FP32 顺序累加；按序读 A/B 并写回一个结果 word。 |
| BF16 兼容包装器 | `ai_bf16_dot_fp32_core` | 否（兼容/独立验证） | 固定选择 BF16 格式的旧接口包装器；顶层产品路径使用混合精度核心。 |
| 矩阵核 | `ai_tensor_matrix_core` + `ai_tensor_matrix_array` | 是 | ABI/SPAD 仍按 4×4 tile-major；top 默认 16×16 INT8 array；Banked Read 默认最多 8 笔有序 outstanding 和 fault drain；next-K ping-pong prefetch/MAC overlap、K≤64 A-tile reuse 和最多四个 16×16 B macro-tile 的 command-local cache；`0x52` GEMV 支持 16 列面板到 N=256；FSM/code coverage 和 PPA 仍开放。 |
| SFU | `ai_tensor_sfu_core` | 是 | Softmax、causal Softmax、RMSNorm、LayerNorm、Residual、GELU、SiLU、requant。 |
| SFU 流式快速路径 | `ai_tensor_sfu_stream` | 是，SFU 子模块 | Round 34：在同一 32-bit SFU 端口上用多 outstanding 顺序读执行 Residual/GELU/Requant、≤256 元素的 LayerNorm/Softmax（行缓存 + 精确行倒数）；其余配置回退原 FSM；不改 ABI/仲裁器；`+define+AI_SFU_LEGACY_ONLY` 强制原路径。 |
| 除法器 | `ai_unsigned_divider` | 是，SFU 子模块 | 用于 Softmax 归一化等定点除法。 |
| 整数开方 | `ai_integer_sqrt` | 是，SFU 子模块 | 用于 RMSNorm/LayerNorm 的均方根或方差相关计算。 |
| 卷积核 | `ai_conv3x3_linebuffer_core` | 是 | Conv3x3 与 Depthwise Conv3x3 的 line-buffer 路径。 |
| KV 核 | `ai_kv_cache_engine` | 是 | KV-cache 的写入、按 head/token/stride 读取等 primitive。 |


## 8. 下一步（V1.10 发布后）

V1.10 已完成 **ASIC Front-End Final Release**（`7bad77d1` RTL 统一、`asic_product` 配置冻结、5-corner Setup STA、Formality `95/96` + Top `SUCCEEDED`、PrimePower SAIF、300/300 无 SDF 功能 GLS 与 7/7 Checker 自检）。后续物理实现与未闭合项（Matrix LEC 432U、全芯片 UVM 覆盖率、Pre-CTS Hold、复位 Removal、全芯片 DFT、LVT 时序模型、SDF GLS 与 APR/CTS）已统一登记在 [WAIVER_REGISTER.md](../verification/WAIVER_REGISTER.md)（`R01`–`R08`）。
