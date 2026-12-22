# NMAForge V2.2 R2 复现

解压后执行以下命令。第一个参数指向拥有 PIN 的本地 Git 仓库，第二个参数是可写的现有父目录。路径不要带空格，沿用原 VCS 环境。

```bash
sha256sum -c contents.sha256
bash replay.sh /path/to/NMAForge /tmp
```

需要 VCS 与 UVM 1.2 授权环境、Linux、Git、Bash、GNU make、GCC、Valgrind、Python 3.10+、NumPy。实测版本见 versions.json。默认两个并行作业，资源不足时在命令前设置 R2_JOBS=1。工具须能从 PATH 等正常环境配置定位，不能直接照抄历史命令中的本机路径。脚本不依赖旧 worktree、原始 trace 或已编译的 simv。R1 包仅用于可选的历史溯源，提供原 R1 目录后可另执行 python3 research/v2.2/r2/history.py /path/to/R1。

脚本在全新 OUT 下建立 detached worktree，先运行原版 make test 和原版长任务 506/507，再应用 study.patch 和复制研究脚本，核对 source.sha256，复跑 Host、probe、clean、完整矩阵及审计，最后生成中文报告。原版命令和其他命令都在 replay.sh 内。历史编译参数见 commands，原版与 clean 使用 dv/system/sw_validation/sim 下的 sw_validation.f，probe 在相同 cwd 将该文件的 TB 路径改为 OUT 下只读观察副本，C 作用域标记在 OUT/overlay 内生成。模拟运行在各 try 目录。overlay.diff 记录原始变换，monitor.diff 记录相对 R1 的增量。历史路径仅为审计证据。默认不生成整机波形。主程序在任一失败时以非零状态停止，保留现场。

中断时先检查 OUT、进程、资源、授权及日志，确认原进程已结束、两个构建完整并且源没有变化。以下命令在复跑产生的工作树内运行，OUT 指向该工作树的父目录，禁止用它修改随包历史证据。每个成功 key 仅复用一次。未完成尝试保留，新尝试单独编号。若更改分析器先把 derived 改名保留再重新解析。

```bash
export PYTHONDONTWRITEBYTECODE=1
K=research/v2.2/r2
R2_JOBS=1 python3 -u "$K/run_r2.py" "$OUT" run
python3 "$K/collect.py" "$OUT"
python3 "$K/report.py" "$OUT"
```

## 数据字典

- 以 run 唯一识别样本。名称内含 build、variant、gate、case、seed。variant 是请求值，effective 由 DV 打印、preflight、stage 和实际门铃交叉确认，5 表示 B2b。guarded 为对象保护开关，threshold 和 budget 为字节，0 预算表示物理全容量，policy 为 GEMM 策略，M2/M3/M4 为实际调用数，block 为 LN 行数。attempt 为成功尝试，原版及不适用字段记 N/A。计数从 stdout 单份解析，未将 run.log、重试和多表引用重复计样。
- runs.csv 每次 probe 完整模型一条。start/end 窗口为左闭右开，total_cycles 以 aclk 为单位。busy、cp、idle 取自 DUT 观察位，guard 是 Host 保护读写拍数，guards 是 Runtime 的检查次数，validation_ticks 为其计时。poll_delay_cycles 为软件请求值，delay 为实际经过的边沿间隔。DDR、delay、poll、other_mmio、guard、unknown 互斥。poll 是等待调用内的控制读，不包括 CPL 数据槽。CPU 参考与不耗仿真时间的 C 代码不纳入硬件计时。direct 与 qdma 为启动数，in/out_B 以加速器为参照。ar/aw 计 burst，beats 计握手拍。ln/sm 为 LN 和 Softmax，gap 为同组后一次 launch 减前一次 done，launch_interval 为启动间隔，p50/p95 为 NumPy 线性分位。gap 含多类服务，不能全算控制损失。
- paired.csv 的 run 为目标，control 为起点，saved 和 d_ 字段均为起点减目标。relative_pct 分母是起点，pp 分母是同配置 B0，speedup 为 B0/目标。ratio_R1 仅锚点 B1→B2 有效。outside_ln 为整网差扣除九组差。layers 与 layer_delta 按 0 前段、1–4 各层、5 尾段划分。尾段包括末端 LN 及后续操作，单独末端 LN 为 ln_groups 的 group 8。
- ln_groups.csv 为组范围，group 为 0–8，gamma/beta 为进程内指针，gh/bh 为从零开始以 65599 乘加 uint32 元素得到的 64 位内容摘要，配合组号、generation、长度、epsilon 和 beta 有效位识别参数版本。地址只在进程内比较。count 为入口活对象数，objects 为组内峰值，end_cursor 和 footprint 由实际末对象地址和保护布局推算。allocations 为该次调用内新申请总数。tails、bells 从实际 MMIO 统计。B0 沿用旧分配路径，无组级预检。
- traffic.csv 每条是 LN 单次逻辑传输及关联 direct DMA、物理 AXI。transfer 对每个组和角色从 0 开始，start/end 包含内部 DDR、配置、poll 和 delay。config_ticks 是 dma_cfg 类寄存器子集，other_active 为 DMA 之外其余 DUT 活动并集。last_axi 包含写响应。不能将嵌套的 DMA 或 AXI 时长再加入 Host 总数。
- ln_rows.csv.gz 与 sfu_phases.csv 含每条命令的 slot、task、seq、提交至消费时刻。done、visible、consume 分别为引擎完成、完成尾指针可见和软件消费。x_last、param_last、stats_end、eligible、advance、write_first、write_last 为采样沿。param_only 是仅参数未齐造成的延迟，slack 为统计完成减最后参数返回。competitors 统计同拍有其他客户端被拒的参数 grant 数。P0–P12 依次为空闲、流式、X 读取、均值、方差、均方、开方、逆、Softmax 求和、倒数、输出、排空、结束。div、sqrt、rsp_gap、port_wait 是可重叠状态位。softmax.csv 给出逐行 API 时间与控制开销。
- host_dut.csv 为互斥交叉表，mask 低位到高位为 Matrix、SFU、其他计算、Conv、KV、DMA、处理器、描述符、完成。state 对非零 mask 统一标 busy，空闲按依赖、已发布未启动、可见未消费、未知队列、未发布、未知优先。状态描述共现，无法独立确认因果。sensitivity.csv 是 DDR 服务成本算术替换。
- checks.csv 列每个通过样本，原版两例与干净复核单列。directed.csv 是有意注入或边界测试，attempts.csv 为所有研究版本尝试，failures.csv 为非预期失败，expected.json 是分阶段清单。manifest.json 与 commands、minimal 保留审计线索。原始完整 trace 仅保留于执行机，可用复跑脚本重新生成。
