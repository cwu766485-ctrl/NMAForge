# NMAForge V2.1 第一阶段联合优化验证

2026-12-20 | Stage 1 PASS | Awaiting review

## 结论

在 V2.0 固定产品 RTL 上，Roll+K64 联合原型四项全模型用例均通过。
联合方案同时获得 K64 的周期收益和 Roll 的动态工作区收益，四项均达到
评审规定的周期和工作区上限。周期交互项为 0 cycles。

- 新建研究分支 `research/nmaforge-v2.1-k-tiling-spad`，独立工作树
  `/home/ray/nmaforge-v2.0/worktree-v2.1`。
- 继承 V2.0 结项提交 `40cb5d15d879ad7fa49c3c407fab4d9a1d66070f`。
  产品代码固定 SHA 为 `797b0efa6f57afaf4895e69c1cd990b69d0c669e`。
- 原始 V2.0 回传 ZIP 完整性通过，SHA-256
  `1d19210787f7a970943801cc48056c003d3b44dec6816b96bd266e4bc4526a9e`。
  四个历史变体 16/16 CHECKED、64 层，三张 CSV 逐字节复现。
- 联合 Matrix C 实际编译源 SHA-256
  `dec25ca46eee79b004a8caf79884fa7f82dfbe0f4b161788914599ad6f569668`。
  与原生成器预期一致；独立快照仅该 C 文件与固定源码不同。
  RTL、DV、其他 SW 文件逐目录比较一致。
- VCS V-2023.12-SP1 Full64、UVM 1.2、DPI-C、asic_product，四 Bank 512 KiB，
  CNM=0、Matrix B cache=0、burst=32，seed 20261218、guard=1、
  DMA threshold=256 B、phase10 case 6–9、long-task。
  新编译/仿真/collector 返回码为 0，四项运行 184.8 s（jobs=2）。

## 四格结果

每行的周期来自同一模型、模式和配置的独立测量。Exact、K64、Roll
为 V2.0 已重新审计的原始实测，Roll+K64 为本轮新增实测。

| Case | 模型 | Exact / Roll cycles | K64 / Roll+K64 cycles | 联合周期下降 | Exact / K64 工作区 B | Roll / Roll+K64 工作区 B | 联合工作区下降 |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 6 | M3 GPT | 1,386,624 | 1,104,960 | 20.31% | 34,420 | 21,860 | 36.49% |
| 7 | M3 ViT | 1,355,521 | 1,089,325 | 19.64% | 34,116 | 21,556 | 36.82% |
| 8 | M4 GPT | 1,395,452 | 1,117,388 | 19.93% | 20,084 | 14,692 | 26.85% |
| 9 | M4 ViT | 1,363,692 | 1,100,736 | 19.28% | 19,780 | 14,388 | 27.26% |

动态工作区 W = SPAD highwater − 9,280 B。尾端 4 B guard 单独计入预算。
产品 SPAD 容量保持 512 KiB。

| Case | 联合周期实测 / 上限 | 联合工作区 B 实测 / 上限 | 相对 K64 额外周期 | 交互项 cycles | 判定 |
| --- | ---: | ---: | ---: | ---: | --- |
| 6 | 1,104,960 / 1,127,059 | 21,860 / 27,536 | 0% | 0 | PASS |
| 7 | 1,089,325 / 1,111,111 | 21,556 / 27,292 | 0% | 0 | PASS |
| 8 | 1,117,388 / 1,139,735 | 14,692 / 16,067 | 0% | 0 | PASS |
| 9 | 1,100,736 / 1,122,750 | 14,388 / 15,824 | 0% | 0 | PASS |

周期上限为 min(floor(0.95 × Exact), floor(1.02 × K64))，
工作区上限为 floor(0.8 × K64_W)。交互项为
T(combo) − T(K64) − T(Roll) + T(Exact)。

## 联合原型遥测

| Case | descriptors / completions | GEMM | Issued MAC | DMA read B | DMA write B | Matrix/DMA overlap cycles | Matrix MAC cycles | MMIO 总数 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 6 | 873 / 873 | 240 | 3,538,944 | 496,640 | 181,248 | 0 | 13,824 | 110,800 |
| 7 | 855 / 855 | 229 | 3,346,432 | 490,752 | 172,288 | 0 | 13,120 | 109,393 |
| 8 | 1,065 / 1,065 | 240 | 3,538,944 | 496,640 | 181,248 | 18,736 | 13,824 | 113,821 |
| 9 | 1,036 / 1,036 | 229 | 3,346,432 | 490,752 | 172,288 | 17,434 | 13,120 | 112,205 |

联合正确性 4/4 PASS，16/16 层各 1,024 元素通过（16,384 个元素），
最终 logits 4/4 通过（GPT 每例 4,096 元素，ViT 每例 16 元素）。
四格审计 16/16 CHECKED，64/64 层。每例 UVM WARNING/ERROR/FATAL 为 0/0/0。
描述符提交、完成、退休数一致；无未匹配 completion、Golden skip、CPU GEMM
回退、DMA payload/address 错误或错误完成。guard、对象回收和 M4 overlap
由原 checker 验证。四格有效 MAC、issued MAC、DMA R/W 字节数一致。
联合编译出现两条与 V2.0 相同的既有 CFLAGS `-std=c11` 用于 C++ 告警，
无新告警或编译失败。运行零失败、零重试。

实测过程中未采集旧 C 真实流量、A-cache 命中率、物理时序、PPA 和能耗。

## 证据与复现

- [复现命令](REPRODUCE.md)
- [四格逐例遥测](evidence/combo_cases.csv)
- [四格逐层检查](evidence/combo_layers.csv)
- [联合配对与阈值](evidence/combo_pairs.csv)
- [运行配置](evidence/run.json)、[编译命令](evidence/compile_command.json)、
  [原始 runner 结果](evidence/results.json)
- [联合 C 原型补丁](patches/roll_k64.patch)、[冻结生成器](tools/rtl_focus.py)、
  [联合审计入口](tools/audit_combo.py)

本轮完整原始目录 `/home/ray/nmaforge-v2.0/runs/v21_combo_KY6DZi1Y/`。
回传包 `NMAForge_V2.1_Combo_Feedback.zip` 包含上述表、全部四格的日志、
编译/运行配置及原型补丁。V2.0 原始资料继续采用其结项目录。

## 后续验收顺序

依评审指令第一阶段结束后等待评审。第二阶段扩大验证尚未执行。
按相同四格补充 seed 20261219/guard=1 与 20261220/guard=0 共 32 项，
总计 48 项，避免重复统计 20261218 focus。另需 K=60/64/68、252/256/260、
K256 对照、24/32 KiB 与临界 ±4 B、M2、AXI 背压、队列绕回、超时、
abort/reset 安全回收。扩展通过后方进入 Runtime 配置开关和 K16/原槽位回退集成，
重放四格并验证正常软件入口。硬件与 Final Release 独立保持研究隔离。

## Round 1A 补充核验与完整评审

2026-12-20 按正式 Round 1 指令复核。已完成 Round 1B 的四格原始 CSV
重新从日志审计，结果逐字节一致，因此沿用已有 VCS 运行。新增直接链接实际
VCS 编译的联合 Matrix C（SHA-256 已验证）的 Host probe。Mock 只增加 descriptor
采集钩子，使用已有四层/最终输出独立 reference 检查，不修改产品 C、RTL、
Golden、原 checker。候选 C 的 trace_map 检查活跃 C 分配包含关系及最大槽数。

GCC 8.5.0 首次尝试 ASan 链接失败（缺少 libasan.so.5.0.0），同时诊断
probe callback 类型不匹配。修正辅助 C callback 使用 Runtime 规定的
`void *` 签名，以本机 Valgrind 3.22.0 Memcheck 完成检查，不改变产品源码或系统库。
编译无告警，返回码 0。24 个 Host 模型试验 18 PASS、6 个预期 RANGE，
全部符合验收；36 个独立 GEMM 数值检查通过（M=20、N=48，K=60/64/68/252/256/260，
M3/M4，随机及 INT8 极值）。Memcheck 报告 24,140 allocations / 24,140 frees，
退出时 0 bytes / 0 blocks，0 errors / 0 suppressed。所有容量拒绝均保留，
且检查 guard、SPAD cursor/count/fault、pending ID、事件、descriptor/completion 守恒。
该结果表征 Host 模型，RTL 背压与异常生命周期仍需 Round 3 验证。

| 模式 | GPT / ViT 24 KiB 总预算 | GPT / ViT 32 KiB 总预算 | 绝对高水位 GPT / ViT (B) | C Slot 最大实测 |
| --- | --- | --- | ---: | ---: |
| M2 联合 | PASS / PASS | PASS / PASS | 21,924 / 21,620 | 1 |
| M3 联合 | RANGE / RANGE | PASS / PASS | 31,140 / 30,836 | 1 |
| M4 联合 | PASS / PASS | PASS / PASS | 23,972 / 23,668 | 2 |

四项 M3/M4 各自总预算等于 highwater 时 RANGE，highwater+4 时 PASS。
预算包含 9,280 B 队列保留区域和末端 4 B sentinel；物理 SPAD 仍为 512 KiB。
原 C 的分配式为 mt×nt，当前两模型的最大 FFN 输出 16×256 对应 16 个槽；
联合 C slot 上限 M3=1、M4=2 已以实际分配钩子检查。M2 已有原生单槽，
Host 联合版在 24 KiB 和 32 KiB 下均成功，但 GPT/ViT Host DMA 输入分别为
868,352/850,176 B、输出 377,856/368,896 B，明显高于 M3/M4；需 RTL 性能对照。

### 微架构分析

| Case | 同频加速比 | Descriptor 下降 | GEMM launch 下降 | Matrix Busy Exact → 联合 | CPU Wait Exact → 联合 | MMIO Exact → 联合 | SPAD Contention Exact → 联合 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 6 | 1.2549× | 41.68% | 72.22% | 236,160 → 56,448 | 717,990 → 506,214 | 149,936 → 110,800 | 0 → 0 |
| 7 | 1.2444× | 40.87% | 72.07% | 223,709 → 54,086 | 699,942 → 499,938 | 146,383 → 109,393 | 0 → 0 |
| 8 | 1.2489× | 36.94% | 72.22% | 238,656 → 62,096 | 711,603 → 503,427 | 152,477 → 113,821 | 4,960 → 5,560 |
| 9 | 1.2389× | 36.32% | 72.07% | 226,029 → 59,312 | 694,087 → 497,323 | 148,763 → 112,205 | 4,588 → 5,164 |

- K64 以 64 为上界，对不能整除的 K 反复折半至 16，保留首片初始化、
  后续 GEMM_ACC 及 4 个 INT8 对应的 descriptor K word。布局重新打包，
  A/B slot 使用 16×step 字节。当前全模型的 MAC cycles 和外部 DMA payload
  恒定，Matrix busy 减少 73.76–76.10%，MMIO 减少 24.57–26.10%，
  CPU wait 减少 28.35–29.50%。Matrix MAC/busy 比值提高约 5.8%→22.1–24.5%。
  这些计数说明描述符/调度及非 MAC busy 时间缩减；各计数窗口可重叠，
  不应相加分摊总周期。原 Host descriptor 统计表明 GEMM_ACC 从
  GPT 672、ViT 639 降至 48，逻辑旧 C 字节需求分别从 688,128/652,032
  降至 49,152（实际 SPAD 物理读流量尚未采集）。
- Roll 把 C 物理地址由逻辑 output index 改成组内 slot。M4 先对两个 B
  slot 发 QDMA，首个 Matrix descriptor 等待对应 ready bit，并执行
  clear；两组提交通过 run_batches → nma_rt_submit_wait → nma_wait_all
  等待匹配 completion，随后检查事件清除。GELU/requant 逐项等待完成，
  read_from_spad 完成读回后才推进 ti 至下一组，因此已验证成功路径的
  RAW、WAR、WAW 由这些顺序屏障和独立 B/C slot 约束。错误/超时必须
  验证 fault 隔离、accepted response drain 与 reset 后 generation；
  Mock 的串行执行和成功路径 RTL 无法覆盖全部故障交叉。
- M4 的联合结果比 M3 GPT/ViT 分别多 12,428/11,411 cycles。其
  overlap 达 18,736/17,434 cycles，但额外 QDMA descriptor 为 192/181，
  MMIO 多 3,021/2,812，Matrix busy 多 5,648/5,226，SPAD contention 为
  5,560/5,164（M3 为 0）。CPU wait 反而少 2,787/2,615。额外调度和
  竞争是已观察因素；各因素的独立周期贡献需进一步观测。M3 优先于
  32 KiB 的速度场景，24 KiB 更适合比较 M4 与 M2 的速度及流量。
- Mixed-K：当前 K=60/68/252/260 会回退 step=16，K=64/256 使用 64；
  36 项 Host dot 验证通过。对 K=68 当前 5 片、K=260 当前 17 片，
  若允许完整 K64 加 4 元素尾片，理论上为 2/5 片。需要验证不同
  K slot 步幅、A/B 布局、尾片对齐及 M4 描述符依赖后再判断 RTL 收益。

### 架构评审判断

| 方案 | 判断 | 理由 |
| --- | --- | --- |
| Exact | GO | 四格正确性及 Host 临界容量符合原分配合同。 |
| K64 | GO | 四模型周期下降 19.28–20.31%，MAC 一致。 |
| Rolling C | GO | 工作区下降 26.85–36.82%，当前成功路径周期相同。 |
| Roll + K64 | GO | 四项联合 gate 通过，interaction=0；进入 Round 2。 |
| M2 + K64 | CONDITIONAL GO | 本轮 Host 24/32 KiB 通过，需与 M4 比较 RTL 周期及 DMA。 |
| Mixed-K Tail Tiling | HOLD | 当前策略 Host 边界正确，混合尾片收益仍为理论。 |
| 正式 Runtime 集成 | CONDITIONAL GO | 软件候选值得集成，先通过多 seed、预算和异常生命周期。 |
| 硬件架构修改 | HOLD | 先获取旧 C 物理流量、SPAD grant/stall、A-cache、长 K、面积/时序/功耗证据。 |

### 补充证据

- [直接 Host probe](tools/host_focus.py)
- [Host 容量、MAC 与 C slot 数据](evidence/host_focus/host.csv)
- [Memcheck 日志](evidence/host_focus/memcheck.txt)及[运行配置](evidence/host_focus/run.json)
- [首次 ASan 编译诊断](evidence/host_focus/asan_compile_fail.txt)

新增 Host 试验使用原有联合 VCS 快照，无需新仓库或新 RTL 编译。
本轮研究 worktree 的磁盘占用约 212 MiB，VCS 联合批次约 301 MiB（含
重用的固定 SHA 快照约 212 MiB、VCS csrc 约 35 MiB、simv.daidir 约 50 MiB；
具体见仓外目录，现有产物仍保留）。本次补充 Host 目录约 620 KiB。
第一轮前已存在的 V2.0 数据、原工作树、V1.11 与 release 引用均保留。
本轮不再生成 ZIP。

后续 Round 2–4 已按用户授权执行，完整研究验收见
[Round 2–4 结项报告](ROUND234.md)。
