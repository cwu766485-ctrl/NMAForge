# R5 H1 精确融合工程复核

## 基线与 ABI

R4 交接 SHA-256 为 `3a3ff0c361451a29855be40d2a8fc62de0a7113f49b5536c3a332f2d556ec284`。1261 个 ZIP 成员，1260 个内容摘要，716 个历史原始文件（1,860,884,663 B）及 R4 55 个源码摘要均复核一致。R2、R3、R4 依序恢复于 PIN b6b5ec8276981c627ea4b1c92346a111a5e0d245，A0、A6、H1 在重新编译的 probe 和 clean 上精确复现。

| 模型 | A0 | A6，关闭/旧指令 | H1 | H1 净节省 | R5_X 非融合 | R5_X 融合 | 新路径独立节省 |
|---|---:|---:|---:|---:|---:|---:|---:|
| TinyGPT2 | 738139 | 683823 | 645519 | 38304 | 579049 | 540745 | 38304 |
| TinyViT | 724799 | 675756 | 637452 | 38304 | 570982 | 532678 | 38304 |

R4 A6 含 LN→Requant 的 SPAD 批量直连、两 tile Matrix 和两个 GELU→Requant 事件依赖链的并批。H1 复用 0x3C 研究编码和 CAP2[12]，还须显式选择 `NMA_R4_FUSE=1` 才发融合指令。编译开关缺省关闭。最终 R5 软件路径的同源、同 seed 配对分别节省 6.615% 和 6.708%，无外部 DMA 或 MAC 变化，精确复现 64 个融合任务对应的 64 对旧任务。实际旧硬件与请求开启的 R5 软件兼容由 R5off clean 样本验证。

## 逐 tile 还原

模块测试真实 256 元素旧链 837 拍，融合 324 拍，1792 组（458752 个元素）覆盖所有 shift 及有符号边界，原 C Golden、独立 Python、两段旧 RTL 共同对照。模块输出 `module_replay/stdout.log`。数据端口每 tile 旧链 512 读、320 写，融合 256 读、64 写。两个模型均减少 16384 次 32-bit 读、16384 次 32-bit 写（各 65536 B），总计 131072 B 内部流量。

两模型实际 FFN GEMM 全窗口均为 151716→113412 拍。实际忙时间 53952→20864 拍，每 tile 843→326 拍。相对于无阻塞模块差额 64×513=32832 拍，实际 38304 拍的差额 5472 可精确分解。

| 成分 | 节省拍 |
|---|---:|
| 模块理想差 | 32832 |
| 系统 SFU busy 额外差 | 256 |
| 同窗 DUT 联合空闲差 | 5024 |
| 剩余非 SFU active 并集差 | 192 |
| 合计 | 38304 |

窗口内 Matrix 13312 拍和 DMA 18024 拍分别保持一致。CP busy 69696→36416 拍，与 SFU 等活动重叠。Host 互斥服务另闭合，指令 DDR 6144→4096，完成槽 4608→3072，CPL tail 1152→768，CPL head 1344→896，delay 19956→13332。不能把 Host 差值再次加至上表。数据 DDR 38912 拍保持一致。逐任务最后接受写、done、CPL start、retire、可见、Host head 消费及输出搬运均见 `r4_tile_lifecycle.csv`。Macro 切换时 processor CPL tail mux 临时回拨，消费按实际 CPL writer 和匹配的发布指针重算。原始断言失败和修复重跑均保留。

## OOC 同边界复核

DC V-2023.12-SP1，PT V-2023.12-SP2；TSMC28 SS125、R4 OOC 4 ns、0.1 ns uncertainty、0.4 ns I/O delay、0.01 load 和原 reset 约束；快角 FFM40 独立复用映射网表。

| 项目 | 关闭 | 开启 |
|---|---:|---:|
| 面积 µm²（含 SRAM） | 97945.236621 | 98143.882620 |
| 边沿寄存器 | 6843 | 6876 |
| SS125 setup WNS/TNS | 无违例 | 无违例 |
| SS125 hold WNS/TNS (ns) | -0.07 / -3.44 | -0.07 / -2.95 |
| SS125 hold NUM | 1236 | 1171 |
| FFM40 setup | 无违例 | 无违例 |
| FFM40 hold WNS/TNS (ns) | -0.10 / -276.42 | -0.10 / -278.16 |
| FFM40 hold NUM | 6652 | 6689 |

面积增量 198.646 µm²（0.203%），边沿寄存器增量 33 个（32 位中间结果和一个 valid）。NUM 为 PT 在对应全局时序类别报告的违例数，不能解释为门数。两快角的 pre-layout hold 仍有实际违例。R5_X 同频假设下，相对于 A6 类非融合软件，在保持至少 5% 墙钟时延降幅时，GPT 允许频率比不低于 0.983000，ViT 不低于 0.982016。完整顶层 PPA 在最终报告列明。

SS125 setup 最差路径（报告精度下 slack=0.00 ns）关闭版为 stream_u/sb_p1_r_reg[8] → stream_u/sc_norm_r_reg[18]，开启版为 stream_u/x_cache_u/g_32.u_sram/u_macro → stream_u/sum_exp_r_reg[33]。两版 PT check_timing 未报告未约束端点。详细 setup/hold 起终点以及 analysis coverage 由独立路径审计报告给出。

## 完整顶层双角实测复核

| 角 | 融合 | 面积 µm² | 组合 | 时序（不含宏） | setup WNS/TNS/NUM | hold WNS/TNS/NUM | removal 违例 | setup/hold 未测试 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| SS125 | 0 | 1735801.923704 | 438619 | 97570 | 0.00/0.00/0 | -0.02/-1271.23/70754 | 70753 | 3554/3554 |
| FFM40 | 0 | 1735801.923704 | 438619 | 97570 | 0.00/0.00/0 | -0.05/-13.08/1357 | 0 | 3554/3554 |
| SS125 | 1 | 1736166.385708 | 439296 | 97603 | 0.00/0.00/0 | -0.02/-1271.88/70787 | 70786 | 3554/3554 |
| FFM40 | 1 | 1736166.385708 | 439296 | 97603 | 0.00/0.00/0 | -0.05/-12.34/1304 | 0 | 3554/3554 |

同一完整顶层的映射面积净增 364.462004 µm²（0.0210%），时序单元增 33、组合单元增 677，SRAM 宏仍为 38 个、总面积 1321077.193359 µm²。两版 DC 未映射单元均为 0，原 SDC 4 ns 下两版 SS125 和 FFM40 PT setup 均无负 slack。

SS125 全局 hold 的主要项为 aresetn removal（70753→70786 个检查），另各有一个 reg→reg hold 违例。FFM40 实际 reg→reg hold 1357→1304，TNS -13.08→-12.34 ns、WNS -0.05 ns 不变。PT check_timing 未报告未约束端点，但 coverage 仍有未测试检查。DC 高扇出时钟、复位理想网络、无 CTS 与布线等限制需在物理验证中收敛。产品默认启用 HOLD，研究保留 GO。

- 融合 0 / SS125，setup compute_cluster_u/tensor_sfu_u/sum_sq_r_reg_0_ (rising edge-triggered flip-flop clocked by aclk) → compute_cluster_u/tensor_sfu_u/sum_sq_r_reg_63_ (rising edge-triggered flip-flop clocked by aclk)，slack 0.00 ns；hold aresetn (input port clocked by aclk) → regs_u/cmd_size_r_reg_0_ (removal check against rising-edge clock aclk)，slack -0.02 ns。
- 融合 0 / FFM40，setup m_axi_rid[0] (input port clocked by aclk) → m_axi_rready (output port clocked by aclk)，slack 1.19 ns；hold compute_cluster_u/tensor_sfu_u/stream_u/out_idx_r_reg_0_ (rising edge-triggered flip-flop clocked by aclk) → compute_cluster_u/tensor_sfu_u/stream_u/gb_cache_u/g_64_u_sram/u_macro (rising edge-triggered flip-flop clocked by aclk)，slack -0.05 ns。
- 融合 1 / SS125，setup compute_cluster_u/tensor_sfu_u/stream_u/phase_r_reg_2_ (rising edge-triggered flip-flop clocked by aclk) → compute_cluster_u/tensor_sfu_u/stream_u/sb_p1_r_reg_1_ (rising edge-triggered flip-flop clocked by aclk)，slack 0.00 ns；hold aresetn (input port clocked by aclk) → compute_cluster_u/tensor_matrix_u/read_fifo_rd_ptr_reg_0_ (removal check against rising-edge clock aclk)，slack -0.02 ns。
- 融合 1 / FFM40，setup m_axi_rid[0] (input port clocked by aclk) → m_axi_rready (output port clocked by aclk)，slack 1.19 ns；hold compute_cluster_u/tensor_sfu_u/stream_u/out_idx_r_reg_0_ (rising edge-triggered flip-flop clocked by aclk) → compute_cluster_u/tensor_sfu_u/stream_u/gb_cache_u/g_64_u_sram/u_macro (rising edge-triggered flip-flop clocked by aclk)，slack -0.05 ns。

原始报告位于 top_ppa_0 和 top_ppa_1；四个 mode/corner 的独立复算见 top_ppa_audit.csv。
