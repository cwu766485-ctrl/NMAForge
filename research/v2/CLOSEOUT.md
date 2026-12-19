# NMAForge V2.0 架构筛选结项

2026-12-19 | CLOSED · Architecture Screening | V2.1 允许启动

## 结项决定

依据 Round 1 实验包、Round 2 的固定 SHA 真实 RTL 实测以及用户提供的《NMAForge V2.0 选型评审与 V2.1 启动条件》，结束 V2.0 的首批候选筛选。Exact、K64、Roll 进入 V2.1 复验，先验证 K64 与滚动 C 的联合效果，再完成扩大验证和正式 Runtime 源码集成评审。当前结项提交仅记录研究证据、已验证原型补丁和接续要求。

- 研究分支为 `research/nmaforge-v2.0-screening`，固定产品源代码 SHA 为 `797b0efa6f57afaf4895e69c1cd990b69d0c669e`。
- Round 2 执行阶段四组独立 Git archive 快照、独立 VCS 编译和原始 checker/collector 审计全部完成。
- 本次结项重新审计原始批次，16/16 CHECKED、64/64 层，三张 CSV 逐字节复现原审计结果，反馈 ZIP 哈希及完整性正确，四份 RTL 哈希全部匹配。
- 研究工作树只新增研究资料。产品源码、RTL、原测试、checker、Golden、源列表、原归档表均保持固定版本。发布引用和原工作区受保护，无远程更新。

## 最终数据

VCS V-2023.12-SP1 Full64、DPI-C、UVM 1.2，asic_product 512 KiB 四 Bank，Phase 10 case 6–9，seed 20261218，guard=1、DMA threshold=256 B。

| Case | 模型 | Base = Exact = Roll (cycles) | K64 (cycles) | K64 净省 cycles | 周期下降 | Roll 动态工作区 B | 下降 |
| --- | --- | ---: | ---: | ---: | ---: | --- | ---: |
| 6 | M3 GPT | 1,386,624 | 1,104,960 | 281,664 | 20.31% | 34,420 → 21,860 | 36.49% |
| 7 | M3 ViT | 1,355,521 | 1,089,325 | 266,196 | 19.64% | 34,116 → 21,556 | 36.82% |
| 8 | M4 GPT | 1,395,452 | 1,117,388 | 278,064 | 19.93% | 20,084 → 14,692 | 26.85% |
| 9 | M4 ViT | 1,363,692 | 1,100,736 | 262,956 | 19.28% | 19,780 → 14,388 | 27.26% |

16/16 全模型 PASS，64/64 逐层检查及 16/16 最终 logits 检查通过。所有用例 UVM Warning/Error/Fatal 为 0，MAC、Golden、DMA、生命周期与 guard 检查满足原验收条件。四组各有相同两条既有 CFLAGS 语言选项告警，保留原诊断。零仿真失败、零重试、零证据不足。

H 为 SPAD 高水位，动态工作区 W=H−9,280 B；尾端 4 B guard 独立计入容量预算。Roll 节约的是软件动态工作区，产品 SPAD 容量仍为 512 KiB。

## 架构决策

| 项目 | V2.0 结论 | V2.1 处置 |
| --- | --- | --- |
| Base | 历史数据精确复现 | 冻结为对照 |
| Exact | 当前全容量下数值、描述符、工作区、周期一致 | 32 KiB 预算与实际地址/对象准入边界复验 |
| K64 | 四项均超过 5% 性能筛选线，MAC 与 DMA payload 保持一致 | 优先结合 Roll 验证，保留 K16 回退；K256 待测 |
| Roll | 四项净工作区下降超过 20%，周期退化 0% | 验证最后消费者、DMA 完成、事件和复用安全 |
| M3 / M4 | K64 后 M4 仍分别多 12,428 / 11,411 cycles，M4 保有 18,736 / 17,434 cycles overlap | M3 优先作为速度对照，M4 作为工作区约束对照，M2 作为受限容量候选 |
| 联合优化 | 单项收益均已获得证据 | 建立 Exact/K64/Roll/Roll_K64 2×2 实测 |
| 硬件 | 本轮固定 RTL | 长 K、位宽、SPAD 仲裁/Bank mapping 单独立项 |

用户提供的评审截图提出模型规模感知调度、量化分组重排、部分和感知位宽与 K/V Bank remapping 等后续研究方向。接续优先验证真实形状和工作区约束驱动的 Runtime 选择。对旧 C 流量、A-cache、descriptor fetch、event/同步、SPAD request/grant 等建立观测后再评估硬件。上述方向属于评审建议，未在 V2.0 增加对应 RTL。

## 已冻结证据与接续入口

- [Round 2 完整报告](round2/r2_20261219_225902_v8Clqm/REPORT.md)
- [复现说明](round2/r2_20261219_225902_v8Clqm/REPRODUCE.md)
- [16 项结果](round2/r2_20261219_225902_v8Clqm/evidence/summary/cases.csv)、[64 层结果](round2/r2_20261219_225902_v8Clqm/evidence/summary/layers.csv)、[20 组配对](round2/r2_20261219_225902_v8Clqm/evidence/summary/pairs.csv)
- [实验 manifest](round2/r2_20261219_225902_v8Clqm/evidence/manifest.json)
- [Exact 原型补丁](round2/r2_20261219_225902_v8Clqm/patches/exact.patch)、[K64 原型补丁](round2/r2_20261219_225902_v8Clqm/patches/k64.patch)、[Roll 原型补丁](round2/r2_20261219_225902_v8Clqm/patches/roll.patch)
- [V2.1 启动条件与交接](V2.1_HANDOFF.md)

三份补丁均以固定 SHA 的 Matrix C 文件为输入，在仓外分别成功应用，并与对应实测快照逐字节一致。K64、Roll 已各自包含 Exact，接续时不得直接顺序叠加三份补丁。

完整原始目录为 `~/nmaforge-v2.0/runs/r2_20261219_225902_v8Clqm/`。反馈 ZIP 的 SHA-256 为 `1d19210787f7a970943801cc48056c003d3b44dec6816b96bd266e4bc4526a9e`，其 79 个条目与零缺失状态已核验。原始实验包位于 `~/nmaforge-v2.0/input/`。结项复核证据位于 `~/nmaforge-v2.0/runs/v2_closeout_x4aoGkm5/`。Round 2 报告记载执行阶段的 Git 状态，本地结项提交发生在其后。

## 边界

本轮验收范围为两个固定模型、一个种子、全容量和默认延迟的成功路径。联合 K64+Roll、多种子、低预算、M2、异常回收、不同背压与长 K 未完成 RTL 验证。旧 C 真实流量、A-cache 命中率及关键路径等待未采集。VCS 模型窗口不含 A53 实际打包/执行耗时。本轮没有板测、综合、PPA、能耗、真实 CPU 性能或产品发布验收结论。

V2.0 架构筛选已结项。V2.1 后续工作由独立研究分支承接。
