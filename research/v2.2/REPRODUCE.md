# V2.2 R1 本地复现与数据字典

在 b6b5ec8276981c627ea4b1c92346a111a5e0d245 独立研究 worktree 根目录保留或解压 research/v2.2。需要已授权的 VCS V-2023.12-SP1、UVM 1.2、GCC、Python 3.12、NumPy、Matplotlib。版本见 manifest.json。禁用 Python -O。工作树外新建空 OUT。执行一条命令即可重跑。

    python3 -B research/v2.2/reproduce.py "$(mktemp -d /home/ray/nmaforge-v2.0/runs/v22_r1_XXXXXXXX)"

本次按同样步骤分阶段执行，边跑边审。绘图依赖在本次 OUT/python 中，可用 PYTHONPATH 指向该目录。历史日志搬迁时 history_logs.csv 标 missing。顺序为 audit_history.py、history_logs.py、map_signals.py、test_parser.py、原 runner clean、run_r1.py、analyze.py、compare.py、detail.py、report.py、archive.py。watch.py 是可选增量审计助手，不启动仿真。采集修复须换新目录，纯分析修复只重读原始文件。完整重算须使用空的 derived 缓存。

## 证据和坐标

- manifest.json 保存两次 compile_sim 实际 argv、cwd、宏、展开参数、编译输入和 simv 摘要。filelist 相对 dv/system/sw_validation/sim 解析。source.sha256 是本机绝对路径，含项目输入、头文件、研究代码及 OUT 覆盖文件，排除商业库。overlay.diff 只涉及监测。commands.json 按原 run_one 参数记录仿真命令。log_index.csv 给出原始路径和摘要。事件只解析 stdout.log，不叠加 run.log。minimal 是标签摘录，raw_gz 仅留本机。
- clean_probe.json 比较原始标签和 runner 计数。checks.csv 每个 build/run 一条，returncode 由原 runner 的 PASS 必要条件确认。日期、指针、CPU 耗时、路径及二进制摘要可能随重跑变化。history_logs.csv 不计入当前通过数。
- phase10_case506 等百位 1/2/4/5 对应 Exact/K64/Roll+K64/K256，6/7 是 M3 GPT/ViT，8/9 是 M4 GPT/ViT。phase21_budget 4/5 为 32 KiB M3，6/7 为 24 KiB M4，10/11 为 24 KiB AUTO。cases.csv 每个 probe 一行，定向指标单列。无适用项留空，稀疏计数列缺项表示未观察到该类，X 单列。每配置固定 seed 一次执行。
- 所有 tick 均为仿真时间除以 10，单位 aclk 周期。上升沿 NBA 前采样，Host 使用 get_cycles 入口和出口，区间左闭右开。事务时间为边沿号。主模型窗口见 sw_val_phase6_models.c:183–207、tb_nma_sw_validation.sv:116–144、nma_sw_dpi_pkg.sv。读写、返回、DMA、descriptor 无跨窗。微基准的 SPAD 和 AXI 汇总为整例，boundary 仅含打印覆盖的 dot 子窗，post 另行验证。phase21_gemm 的 op_index 偶数为 dot，奇数为 post。
- cycle_partition 各 view 独立求和，layer 0/1–4/5 为前、层、后。Host 标签为服务/语义/最内层已插桩调用者。DUT 十进制位图 0–8 位为 Matrix、SFU、其他引擎、卷积、KV、DMA、processor、SPAD desc、CPL。高位 9–15 为 MAC、QDMA owner、tail≠head、依赖未就绪、引擎未就绪、CPL 满、event_on_complete。exclusive 保留引擎组合，无引擎时分控制与空闲。overlap 为位交集。host_dut_overlap 每拍唯一。idle 按发布和服务拆分，idle_causes 优先队满、依赖、引擎、已发布、完成消费、发布前、其余未发布。host_calls 计调用数。
- descriptor_timeline.csv.gz 主键为 run、epoch、seq。slot、wrap 为槽及代次，task 按发射到退休的生存期匹配。同拍允许非严格顺序，done 分引擎 FIFO，完成按任务号和队列交叉验证。缺事件、复位丢弃、ID 重叠、跨界或 checker 错误则拒绝对账。doorbell 只在发布至 fetch 区间内有观测时填值，不能按非空行数计总事务。submit、slot_end、publish、fetch、decode、issue、launch、first/last_spad、done、cpl_start、retire、visible、consume 分别为批开始、写完、tail 可见、抓取、解码、调度、启动、首末接纳、引擎完成、CPL 开始、出队、完成可见、Host head 变化。wait/signal/clear 为事件掩码。events 追 QDMA 到首片、末片和读回。tiles 的 reusable 是保守读回终点。dma.seq 独立编号，queued 分流。batches 用 submit 时间归组。
- op_breakdown 统计 opcode busy，opcode_timing 为时间差总和，批内共享区间会重复。api、api_stats 为最外层算子端到端。mmio_read/write、cmd_slot、ddr、idle、delay 单位拍，stage_in/out、mmio_in/out 为 B。n、desc、submit、waits 为数量。sfu_rows 的 group 从 0 起，Softmax 的 head=group mod 4，row 从 0 起。ln_inputs、stages 中指针只标识同进程同生命周期对象。sfu_phases 的 phase0–12 遵循 ai_tensor_sfu_stream.v，rsp_gap 是 outstanding 非零且当拍无返回，可重叠。p50/p95 用 NumPy higher。
- matrix_fsm 的 st0–15 按 ai_tensor_matrix_core.v:110–125，acc_wait_st9 是 phase=1 且 ST_WRITE 的拍数，live 是 perf_mac_active，drain 是 ST_MAC 减 live。pf_reads 为预取接纳笔数，pf_completed、pf_overlap、pf_wait、highwater 为完成数、重叠拍、等待拍和 FIFO 峰值。matrix_summary 按 K-word 分组。a_versions 的 repeated_physical_B 限一次 GEMM 内同布局、同地址且未覆盖。memory_traffic 以 B 计。旧 C 每次读 16 B，写按 strobe。boundary 的 mixed_desc 按六个输出 tile 乘 ceil(K/上限) 再加既有 QDMA 推导，未验证性能。
- spad_grants 每客户端 valid=grant+denied，ready 为接纳，读固定两拍返回，physical_B 按整行 16 或标量 4 B，write_B 按掩码，bank0–3 为使能次数。scalar_error_unused_x 是旁路标量错误线 X 次数。winner_loser 按被拒客户端拍计，shared 为物理 bank 相交，unknown 为缺少失败方地址。contention 保留首段竞争。axi_transactions 的 issue/first/last/response 为 AR或AW、首末数据、B，size 为每拍 B，valid_B 按 R SIZE 或 WSTRB，outstanding 为读发出时深度。axi 中 first_sum、last_sum 为延迟和，beat_holes 为首末间无本 burst 数据的拍，wait_b 从 WLAST 起算。axi_stalls 按通道 valid 且非 ready。
- paired_deltas、paired_gemm 取目标减基线，host_* 是互斥服务差。replay 是实测区间重放一致性，非预测精度。sensitivity 的 observed/eligible/cut_model 为观测、可建模部分及单因素缩短拍数，samples 为连续区间或可重采样命令数。pct=100 是理想极限。cycles=T−cut_model，reduction=1−cycles/T，speedup=T/cycles。目标间不可加。局部轮询重采样假定服务可提前，冻结其他资源顺序，未建模动态二次仲裁。
