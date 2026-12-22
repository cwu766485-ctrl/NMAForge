# R5 复现说明

PIN b6b5ec8276981c627ea4b1c92346a111a5e0d245。原始 OUT 为 /home/ray/nmaforge-v2.0/runs/v22_r5_3DpMrWWZ，实际工作树为其下 worktree。R4 原始交接包及 SHA-256 按 preflight_r4.py 验证，内附 R3/R2 恢复链。所有实验均在 R5 独立工作树，未做 Git commit。

解压 Feedback.zip 后在授权 EDA 环境执行以下命令，新 OUT 必须尚不存在。

    bash replay.sh /home/ray/workspace/NMAForge /home/ray/nmaforge-v2.0/runs/new_r5_replay all

默认 all 复跑 R4 clean/probe、R5 8 个定向验证及主表、最终 H1/软件/融合对照、种子/Guard/预算、故障、独立 N1/N8 及 N2 权重版本与稳定暖 probe 窗口、旧 SFU、顶层 smoke/seeded 和 OOC/顶层 DC/PT。附加 main 参数只重建核心主表。环境需求 VCS V-2023.12-SP1、UVM 1.2、DPI-C、GCC、Python 3.12/NumPy、Valgrind；私有 PDK 和许可路径复用本机已有 asic/private/env.sh。用户原目录、产品配置和历史结果不应由脚本覆盖。最大两个并发仿真，DC/PT 顺序执行。

恢复链顺序 R2 study.patch、R3 r3a.patch、R4 实际 r3_restore/r4_a/r4_c/r4_b/r4_c_lifecycle/r4_c_session/r4_c_retry/r4_c_full/r4_c_version/r4_b_faults/r4_c_cache_life/r4_c_generation_log.patch，逐层验证源码哈希后应用 r5_increment.patch。R5 增量只包含 C Runtime、模型 forward、DV 定向及被动监控。研究目录另行复制后校验 r5_source.sha256。

## 数据字典

- all_attempts.csv、expected_r5.jsonl、acceptance.json：所有实验尝试、成功和失败、预期键、负向 checker 反测及重跑。每次尝试的 command.json 保存真实 argv 和 NMA_R 选择器。
- model_results.csv、runs.csv、performance_pairs.csv、clean_probe.csv：真实冷前向、同窗周期、逻辑/发射 MAC、外部退休、DMA、预算、paired 分母、同频阈值。
- edges.csv、projection_windows.csv、resident_edges.csv、dataflow_edges_summary.csv、layers.csv：矩阵生产者→残差→LN 边，真实地址、读写、数据字节与寿命。
- sfu.csv、sfu_summary.csv、matrix_shapes.csv、matrix_profile.csv、matrix_wide_internal.csv、direct_wide_addresses.csv：opcode、相位、端口、内部四列块的实际接受覆盖、A cache、prefetch、FIFO。
- host_dut.csv、host_sensitivity.csv、axi.csv、contention.csv、queue_event.csv、macro_children.csv：独立闭合的活动掩码和 Host、指令/数据 AXI、事务反压及生命周期。
- sessions.csv、warm_windows.csv、warm_ops.csv、warm_host.csv、warm_axi.csv、warm_layers.csv：实际独立 N1/N8 完整会话及两个稳定请求的冷/暖前向观测，版本变更 case 单列。
- r4_tile_lifecycle.csv、r4_tile_pairs.csv、r4_ffn_active_masks.csv、r4_ffn_windows.csv、r4_edges.csv：历史原始 trace 逐 tile 对齐与 38304 拍差额复算。
- compile_source_hashes.csv、compile_snapshots/：按实际编译命令和 filelist 的源文件、实际路径及哈希；不同阶段的编译保留各自独立 simv。replay_build.py 逐项校验归档源码 SHA、实际 VCS argv 和 filelist，将原绝对路径重定位到独立 source_replay 目录，每个阶段从实际源码快照重新编译。
- raw_manifest.csv：每次 VCS/UVM stdout、run.log、probe.trace、command.json、result.json 物理文件路径、长度和校验值；完整压缩原始数据在 runs_r5/。包含初次失败，禁止用成功重跑覆盖。r4_raw/ 另保留 R5 独立复核所使用的历史 R4 原始 trace 和日志，并按 R4 原 manifest 校验，解析器优先使用归档内证据。
- ppa_0/、ppa_1/ 与 top_ppa_0/、top_ppa_1/：同边界、同 PVT、同约束的 DC/PT 证据；FFM40 快角报告、实际关键路径、analysis coverage 和未约束端点检查。top_ppa_audit.csv 提取每角完整顶层指标，top_ppa_summary.py 可独立复算。
- REPORT_CN.md、H1_REVIEW.md、DATAFLOW_SPEC.md、RTL_DECISION.md：中文研究报告、精确融合工程审查、SPAD 生命周期规范和架构建议。

产品默认融合关闭。主实验 NMA_R2=4、NMA_R3=7、NMA_R3_REUSE=1、NMA_R3_EXT=1、NMA_R4=6、NMA_R4_FUSE=1。R5=0 是恢复 H1；1/2 为 W4/W1、3=P、4=L、5=PL、6=X。R5_SW 使用相同软件路径且 unset NMA_R4_FUSE。24 KiB EXT 旧最优路径 NMA_R3=9，取消两个 R3 getenv 开关；32 KiB 使用原组合队列。容量不足则请求 X 按实际 preflight 选择 transient L 或原路径。实际 selector 记录在日志和 run manifest，不根据名称推断命中。

所有正常模型运行要求 SW_VAL_PASS、四层及最终输出校验、UVM W/E/F 全零和真实任务退休验证。故意反测的拒绝单独记录在 intentional_negative.json，未计入正常性能样本。禁止将 DPI 主机服务周期直接当作物理 CPU 时间；所有 wall-clock 比较均注明同频假设。

独立实际阶段源码重建已补充验证：R5_probe 从 compile_snapshots 与 VCS argv 重新编译，无错误；实际运行 R5_X GPT 原主样本得到 540745 拍，等于初始主表，日志在 replay_build_verify/ 及 replay_build_run.log。其余阶段的快照与 argv 均通过静态路径、哈希校验。完整 all 入口未再次串行运行全部实验矩阵；本包包含原始 150 次试验实际结果及可重建入口。
