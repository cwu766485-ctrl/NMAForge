# NMAForge V2.1 Round 2–4 研究验收

2026-12-20 · 独立研究分支 `research/nmaforge-v2.1-k-tiling-spad`

固定产品 RTL 基线 `797b0efa6f57afaf4895e69c1cd990b69d0c669e`。
V2.1 Round 1 已由 `82653f9c` 结项，本轮沿用已审计 C 快照及 VCS
环境。在 V2.1 工作树中集成 opt-in Runtime 策略和相应验证入口，
产品 RTL、Golden、ABI 及原验证检查保持一致。完整复现命令见
[REPRODUCE.md](REPRODUCE.md)。

## Round 2 多种子联合消融

使用原有独立 VCS 编译产物，新增两组 seed/guard 配对，每组四变体
× 四模型/模式共 16 项。基线来源已由 Round 1 原审计、Matrix C 哈希
及原编译指令验证。本轮零重复编译及零重复 focus 仿真，新增 32/32
CHECKED、128/128 层及最终 logits；累计 48/48、192/192 层。
八组新增联合配对均满足 5% 周期下降、最大 2% 相对 K64 开销、
20% 动态工作区下降阈值。

| Seed / guard | 模型 | Exact cycles | K64 / Roll+K64 cycles | 联合周期下降 | K64 / 联合工作区 B | 工作区下降 |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
| 20261219 / 1 | M3 GPT | 1,386,174 | 1,104,510 | 20.32% | 34,420 / 21,860 | 36.49% |
| 20261219 / 1 | M3 ViT | 1,355,731 | 1,089,535 | 19.63% | 34,116 / 21,556 | 36.82% |
| 20261219 / 1 | M4 GPT | 1,395,002 | 1,116,938 | 19.93% | 20,084 / 14,692 | 26.85% |
| 20261219 / 1 | M4 ViT | 1,363,902 | 1,100,946 | 19.28% | 19,780 / 14,388 | 27.26% |
| 20261220 / 0 | M3 GPT | 1,344,642 | 1,062,978 | 20.95% | 34,336 / 21,792 | 36.53% |
| 20261220 / 0 | M3 ViT | 1,314,211 | 1,048,015 | 20.26% | 34,048 / 21,504 | 36.84% |
| 20261220 / 0 | M4 GPT | 1,353,470 | 1,075,406 | 20.54% | 20,000 / 14,624 | 26.88% |
| 20261220 / 0 | M4 ViT | 1,322,382 | 1,059,426 | 19.89% | 19,712 / 14,336 | 27.27% |

各配对 Roll 周期等于 Exact，Roll+K64 周期等于 K64；
Interaction=0，MAC 与 DMA payload 一致，UVM W/E/F 均 0。
跨 3 seed 的联合周期降幅 19.28–20.95%，工作区降幅 26.85–36.84%。
seed 与 guard 同时变化，不能单独归因 guard 收益。
[逐例结果](evidence/round2/cases.csv) /
[验收配对](evidence/round2/pairs.csv) /
仓外原始运行 `/home/ray/nmaforge-v2.0/runs/v21_round2_QfXbWyGX/`。

## Round 3 长 K、预算、背压及异常恢复

采用实际 V2.1 工作树 C 源直接编译的 VCS V-2023.12-SP1 Full64、
UVM 1.2 / DPI-C、asic_product 512 KiB 四 Bank、CNM=0、Matrix
B cache=0、32-beat burst、long-task。产品 RTL 无修改。

- 6 个长 K 组合定向用例，分别测试 K64、K256、Roll+K64 的 M3/M4，
  每项 K=60/64/68/252/256/260、M=20/N=48，独立整数 dot 和 GELU/requant
  后处理共 72 个 GEMM/后处理检查，结果逐元素一致。
  AXI gap/jitter/out-of-order 开启，队列大小 5、batch=4，持续绕回。
  每个输出 tile 的独立参考结果验证最终读回与滚动槽复用顺序。
- 3 项联合 Runtime 故障测试，在 resident A DMA 完成后、第一笔
  queued DMA/Matrix doorbell 注入超时或 AXI read SLVERR。验证
  SPAD fault、DDR/SPAD 保留、禁止重新分配，恢复后旧 context 拒绝。
  两种超时分别调用 abort/recover 或硬件 reset；第三例为硬件错误。
- 5 项原 phase8 仲裁/AR/AW abort/队列满/outstanding abort，3 项原
  gate7 reset/abort/DMA error 恢复。17/17 定向通过。
- 首轮 recovery 日志重新初始化 dev，打印 generation 回到 1；
  之前的 stale 检查已在 re-init 前通过。为加强新旧 context 隔离，
  仅修改恢复 test harness，重建 Runtime 而保持驱动 generation。
  独立补编译 3/3 PASS，generation 1→2，旧健康与已 fault 的 context
  都被拒绝，新 context 重新执行相同 GEMM 通过。
- 22/22 容量测试符合期望（14 SUCCESS，8 RANGE），物理 SPAD 仍为
  512 KiB；预算含队列保留及 4 B sentinel。所有成功路径层/输出、
  DMA 数据/地址、MAC、completion/retirement 守恒，预期拒绝没有
  硬件错误 completion、遗漏 DMA 检查或对象泄漏。

### K256 对照（M20×N48×K256，带背压，小队列）

| 模式 | K64 cycles / descriptors | K256 cycles / descriptors | 周期下降 |
| --- | ---: | ---: | ---: |
| M3 | 28,643 / 24 | 22,280 / 6 | 22.21% |
| M4 | 38,025 / 30 | 30,585 / 12 | 19.57% |

K=68/260 当前仍采用 V2.0 整除折半策略，K 维尾片正确。
混合尾片方案需要独立设计与验证。此表包含操作执行及读回的
测量窗口，不等同整网加速比。

### 软件预算实测（seed 20261218, guard=1）

| 预算 | 策略 | GPT cycles / highwater B | ViT cycles / highwater B |
| --- | --- | ---: | ---: |
| 32 KiB | Legacy M4 | RANGE | RANGE |
| 32 KiB | Exact M4 | 1,395,452 / 29,364 | 1,363,692 / 29,060 |
| 32 KiB | 联合 M3 | 1,104,960 / 31,140 | 1,089,325 / 30,836 |
| 24 KiB | 联合 M3 | RANGE | RANGE |
| 24 KiB | 联合 M4 | 1,117,388 / 23,972 | 1,100,736 / 23,668 |
| 24 KiB | M2 K64 | 1,533,911 / 21,924 | 1,506,567 / 21,620 |
| 24 KiB | Auto (调用者 M3) | 1,110,972 / 23,972 | 1,093,997 / 23,668 |

四个联合 M3/M4 预算边界 highwater 时均 RANGE；highwater+4 时
均 PASS。24 KiB Auto 按 GEMM 分配需求选择模式，GPT M3/M4=48/9，
ViT=50/8；未发生 CPU fallback。相较固定 M4，Auto 周期降低
0.57%/0.61%；相比全容量联合 M3 分别增加 0.54%/0.43%。
M2 用较低高水位换取更多 DDR 流量，适合更严格的容量对照。

[容量实测](evidence/round3/budget_cases.csv) /
[长 K 数据](evidence/round3/boundary_gemm.csv) /
[定向结果](evidence/round3/directed_cases.csv) /
[加强恢复](evidence/round3/recovery_recheck.csv)。
仓外原始运行 `/home/ray/nmaforge-v2.0/runs/v21_round34_TygPNvv2/`。

### K256 全模型性能对照

| 模型 | K64 cycles | K256 cycles | 相对 K64 周期下降 | K256 绝对高水位 B |
| --- | ---: | ---: | ---: | ---: |
| M3 GPT | 1,104,960 | 1,083,312 | 1.96% | 43,700 |
| M3 ViT | 1,089,325 | 1,067,677 | 1.99% | 43,396 |
| M4 GPT | 1,117,388 | 1,094,180 | 2.08% | 29,364 |
| M4 ViT | 1,100,736 | 1,077,528 | 2.11% | 29,060 |

K256 整网收益 1.96–2.11%（相对 K64），与定向长 K shape 的 19–22%
收益存在工作负载差异。K256 原 C 槽保留原工作区，当前作为显式性能候选。
AUTO 优先采用已经 3 seed 验证的 K64+Roll，后续可对 Roll+K256 的
容量、周期、故障恢复和混合尾片开展独立筛选。

## Round 4 正式 Runtime 集成

SW Runtime 新增 `nma_gemm_policy_t` 和
`nma_rt_set_gemm_policy()`，默认零值 Legacy 保留原路径。
C Runtime context/stats 增加字段，正常 C 调用方需重新编译。
硬件描述符、completion、寄存器 ABI、RTL 和产品容量不变。

- `sw/operators/nma_ops_matrix.c` 集成 K 维按整除折半、A/B 打包和地址、
  Rolling C、多 mode 分配计划及 side-effect-free AUTO 回退。
  M3 优先保留 residency，容量不足则 M4 再 M2，M4 容量不足则 M2。
  每次 GEMM 使用局部选择，调用者配置不变；M4 事件能力不足时
  AUTO 可使用 M2。仅容量预检失败才允许改选，不在错误或已有
  在途消费者情况下重试。K16 与原槽保留，K256 为显式策略。
- `sw/runtime/nma_spad_alloc.c` 提供共用地址计算的 exact preflight，
  同时检查 alignment、padding、guard、object count、limit、
  generation 和设备状态。无 allocation 或寄存器副作用。
- `sw/runtime/nma_runtime.c` 提供策略切换和故障隔离，
  `sw/include/nma_runtime.h` 公开 API/统计，默认策略不变。
  `sw/tests/test_runtime_operators.c` 覆盖旧模式、全部策略、预检、
  object count 拒绝、自动 M3/M4/M2、容量拒绝及回退。
- 普通 `make -C sw test` 全部通过，含 driver、FPGA host stub 编译、
  Runtime operator tests、GPT/ViT、benchmark；GCC 8.5 严格 warning
  选项无新增告警。第一次指定绝对 BUILD_DIR 时 Makefile 测试执行
  路径附带 ./ 导致无法启动测试，改用相对路径后成功，无产品修改。
  Valgrind 3.22.0 Memcheck：200 allocations、200 frees、0 errors、
  0 suppressed、0 heap bytes at exit。

实际直接工作树的 Matrix C SHA-256：
`450c63e980a13d935d877e86794155e9572b7df6e53214a382a36dcfd48539e7`。
两次编译均使用相同 SW C 源及 asic_product 配置。两条既有 GCC
`-std=c11` 用于 C++ 的告警保留，无新 VCS 编译告警或编译错误。
第二次只加强 recovery test harness（详见 Round 3）。
[实际编译命令](evidence/round3/direct_compile_command.json) /
[源码哈希](evidence/round3/direct_source.sha256) /
[补验源码哈希](evidence/round3/recovery_source.sha256)。

### 直接源码全模型四格重放

| Case | Exact cycles | K64 cycles | Roll cycles | Roll+K64 cycles | Auto cycles | Legacy cycles |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 6 | 1,386,624 | 1,104,960 | 1,386,624 | 1,104,960 | 1,104,960 | 1,386,624 |
| 7 | 1,355,521 | 1,089,325 | 1,355,521 | 1,089,325 | 1,089,325 | 1,355,521 |
| 8 | 1,395,452 | 1,117,388 | 1,395,452 | 1,117,388 | 1,117,388 | 1,395,452 |
| 9 | 1,363,692 | 1,100,736 | 1,363,692 | 1,100,736 | 1,100,736 | 1,363,692 |

16/16 四格重放、4/4 默认 Legacy、4/4 Auto 全模型通过。除周期外，
SPAD highwater、descriptor/completion、GEMM launches、MAC、
DMA R/W bytes、Matrix busy/MAC cycles、overlap、CPU wait、MMIO
和 SPAD contention 均与相应 Round 1 原型逐项一致。Auto 在全容量
等价于联合策略；24 KiB 下按 Round 3 的实际计划进行回退。
默认 Legacy 全模型数据与已冻结 Base 一致。全部 UVM W/E/F=0/0/0，
逐层/最终 logits、MAC、DMA 数据/地址、 guard、completion/retirement
均核验通过。
[28 项全模型直接源码数据](evidence/round4/model_cases.csv)
（含 Round 3 K256 对照） /
[Host 正常回归](evidence/round4/host_tests.txt) /
[Memcheck](evidence/round4/host_memcheck.txt)。

## 总体结项

| 阶段 | 验收结果 |
| --- | --- |
| Round 2 | 新增 32/32 正确，累计四格 48/48、192/192 层，12/12 配对门槛通过 |
| Round 3 | 17/17 定向、3/3 generation 补验、22/22 容量、4/4 K256 全模型 |
| Round 4 | 16/16 真实源码四格重放、4/4 Auto、4/4 Legacy，Host 正常回归及 Memcheck 通过 |

本轮合计新增 102/102 VCS 执行验收（包括 8 个预期 RANGE 容量场景和
3 次增强 generation 的补验）；全部 UVM severity 为 0/0/0。
原始仿真与日志保留在两处仓外运行目录，Round 2 复用已有四组可执行文件，
Round 3–4 编译直接引用 V2.1 正式源码，两次编译目录独立。
未开启全量波形，未复制既有 V2.0 snapshot 或历史仿真结果。
本地研究分支可进入 V2.1 架构结项评审。AUTO 推荐用于已验证场景，
Legacy 默认继续作为兼容入口。K256/混合尾片、更大规模真实模型、
旧 C 真实物理读流量、RTL PPA、FPGA 板测与 release 资格仍需独立研究。
