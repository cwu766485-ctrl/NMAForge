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
