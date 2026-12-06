# NMAForge SpyGlass lint 分类

## 2026-12-04 V1.7 状态

V1.7（commit `ac761b9a`）产品顶层 lint 为 0 Fatal、0 Error、**1 条上报 Warning**、40 条豁免、3 Info。
`lint_baseline.json` 为 0，因此 `./run_spyglass_a8.sh lint` 退出码为 1。剩余项为
`STARC05-1.3.1.3 AsyncResetOtherUse`，端点是 `rtl/compute/kv/ai_kv_cache_engine.v:163` 的 `source_word_r`，
尚未修复或豁免。证据与边界见[静态分析报告](../../docs/verification/STATIC_ANALYSIS_REPORT.md)。

以下各节是历史记录，计数（包括 2026-11-30 的 0 Warning / 21 Waived）只适用于各自日期的 RTL；
`lint_disposition.csv` 同样停留在 v1.5 状态。

## 2026-11-30 Lint / CDC / RDC 全面收敛结案

- **工具与分析边界**：SpyGlass V-2023.12-SP1、VCS V-2023.12-SP1_Full64、VC Formal V-2023.12-SP2；
  `a8_static.prj` 保持 `GuideWare/2023.12/block/rtl_handoff`、`VCS` 行为 RAM 与
  `SPAD_WORDS_PER_BANK=256` 分析覆盖，属于 **pre-layout / pre-signoff RTL 证据**。
- **Product Top Lint（`bash ./run_spyglass_a8.sh lint`）**：
  - 0 Fatal、0 Error、**0 Reported Warning**、21 Waived（`STARC05-2.11.3.1`，0 regex/wildcard）、3 Info。
  - 基线文件 `dv/spyglass/lint_baseline.json` 已锁定为 `0`（`Warnings: 0; baseline: 0; increases: 0`）。
  - RTL 消除全部 114 条 `W415a`、124 条 `STARC05-2.2.3.3`（`InitValUsingNBA`）及 56 条 `W426`
    （重构 `ai_parallel_compute_dispatcher.v` 去除状态修改 task 与源码 pragma）；为
    `ai_conv3x3_linebuffer_core.v` 与 `ai_kv_cache_engine.v` 补齐 `default:` 非法状态恢复后，
    以零通配符精确豁免文件 `dv/spyglass/a8_lint_waivers.swl` 管理 21 条单进程 FSM 风格告警。
- **Product Top CDC（`bash ./run_spyglass_a8.sh cdc`）**：
  - 0 Error、**0 Warning**、37 Info（unsynchronized crossings=0、convergences=0）。
  - 在 `a8_static.prj` 的 `cdc/cdc_verify_struct` 下恢复 SpyGlass 默认 `filter_unused_synchronizer`，
    并在 `docs/spec/SPEC_ZH.md` 明确 `aresetn` 外部同步释放契约。
- **Product Top RDC（`bash ./run_spyglass_a8.sh rdc`）**：
  - 0 Error、**0 Warning**、31 Info（50s）。
  - 在 `a8_static.prj` 的 `rdc/rdc_verify_struct` 下设置 `report_all_reset_cross no`，排除
    32,768 个无复位行为级 SRAM 寄存器的 `aresetn -> NULL` 组合枚举，同时验证单复位域无跨复位域违例。
- **Dual-Clock CDC / RDC（`bash ./run_spyglass_a8.sh dual_cdc` / `dual_rdc` + VC Formal）**：
  - `ai_async_fifo.v` 改为由 `wr_ptr_gray` / `rd_ptr_gray` 组合解码 `wr_ptr_bin` / `rd_ptr_bin`，
    消除归纳不可达状态；`cdc_dual_clock_constraints.sgdc` 在 `event_buffer_u.valid_r` 增加精确
    `cdc_filter_coherency -stop_points` 消除伪跨 FIFO 汇聚 `Ac_conv01`。
  - `dual_cdc` 形式化 `cdc/cdc_verify`：**`Ac_conv01 = 0`、4/4 `Ac_conv04` PROVED、2/2 `Ac_cdc01a` PROVED、0 Failed**；
    2 条有界 `Ac_datahold01a` 由 VC Formal `dv/block/cdc/formal/run_cdc_datahold.tcl` 完成
    **12/12 无界 `PROVEN`（均 `non_vacuous`）+ 6/6 `COVERED`** 补充闭环。
  - `dual_rdc`：**0 Error、0 Warning**、84 Info（15s；保持 `report_all_reset_cross yes`，仅对
    `command_fifo.mem` 与 `completion_fifo.mem` 添加精确 `reset_filter_path`）。
- **功能回归**：`make ai_cnm_signoff`、`make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`（`686.29 us`）、
  `dv/block/cdc/sim`、`ai_async_fifo*` / `ai_ctrl_compute_cdc` / `ai_dma_run`、`fp`（`add-test` / `dot-uvm-test`）、
  `matrix`（`core-random-test`）、`control` UVM、`dma` UVM、`parallel-uvm-regress`（3 seeds）及
  `dv/uvm/sim` `make uvm_compile` 全部通过且 0 UVM error/fatal。

## 2026-11-29 当前工作区最终 lint 复核

- 使用 SpyGlass V-2023.12-SP1 执行
  `cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint`。
  结果为 0 Fatal、0 Error、**343 Warning**、3 Info；基线检查为
  `baseline=397; increases=0`。报告位于
  `dv/spyglass/a8_static/consolidated_reports/ai_accel_top_lint_lint_rtl/moresimple.rpt`。
- DMA 的 `rd_outstanding` 和 `rd_highwater` 已连接到 `ai_accel_top` 的显式实时观测
  端口，CNM 六个 benchmark counter 通过 compute-cluster 观测路径连接。当前报告
  中 `W287b=0`、`W528=0`，没有用空 wire 或宽泛 waiver 隐藏告警。
- 当前 343 条 warning 按规则分类为 `W415a=141`、`InitValUsingNBA=124`、
  `W426=56`、`SepStateNextLogic=21` 和 `AsyncResetOtherUse=1`。这些项目分别涉及
  同一时序块多次赋值、顺序块默认赋值、dispatcher task 更新状态、单进程 FSM 以及
  DMA reset 用途分类，仍需逐项功能/时序审查。
- `cd dv/subsystem/top_smoke/sim && make ai_smoke` 已通过并打印 `TEST PASS`。本轮
  结果仍是 lint 执行证据，不构成 lint 或 CDC sign-off。

## 2026-11-29 SpyGlass methodology 修正与全量复跑

- SpyGlass V-2023.12-SP1 的项目日志表明 `set_option active_methodology` 没有
  选择工程内的 GuideWare。lint 项目现在使用 `current_methodology` 并保留
  `VCS` define 以选择行为级 scratchpad；双时钟专用项目使用
  `current_methodology`、`distributed_fifo yes`，并移除其源文件不使用的 `VCS`
  define。日志确认选中 `GuideWare/2023.12/block/rtl_handoff`，dual CDC 报告也确认
  `distributed_fifo=yes`。
- 在隔离目录 `/tmp/nmaforge-sg-verify.THmQ8i/dv/spyglass` 执行
  `bash ./run_spyglass_a8.sh lint`：0 Fatal、0 Error、**351 Warning**、3 Info、
  waiver 0；基线为 397，`increases=0`。日志为
  `/tmp/nmaforge-sg-verify.THmQ8i/lint.log`。
- 同一配置执行 `bash ./run_spyglass_a8.sh cdc`：setup 0 Error / 0 Warning /
  9 Info；结构 goal 0 Error / **1 Warning** / 37 Info，unsynchronized crossings=0、
  convergence=0。唯一告警 `Reset_sync04` 指向
  `spad_arbiter_u.accept_error_d` 与 `compute_spad_mux_u.response_owner_valid_d_r`。
- 同一配置执行 `bash ./run_spyglass_a8.sh dual_cdc`：setup 0 Error / 0 Warning /
  13 Info；结构 goal 0 Error / **4 Warning** / 96 Info，unsynchronized crossings=0、
  convergence=0、waived messages=0。四条均为 `Ac_conv04 Control Bus Gray Encoding`，
  消息显示 `Gray encoding check:DISABLED`，目标为 command/completion FIFO 的四条
  同步 Gray 指针总线。日志为 `/tmp/nmaforge-sg-verify.THmQ8i/dual-cdc.log`。
- 版本/配置变化使本次 351 条不能直接与先前不同 RTL 快照或旧 methodology 的总数作
  代码降噪比较。它是本次工作树的 lint 基线复核；397 仍只是规则/文件回归上限。
- 在隔离 VCS 工作树使用 VCS V-2023.12-SP1、`-licwait 1`：
  `make ai_smoke AI_RANDOM_CASES=4 AI_SEED=12345` 和
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 均 `TEST PASS`；
  `make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset ai_ctrl_compute_cdc AI_SEED=12345`
  四项通过，其中随机 FIFO accepted=256/received=256。独立 command-path 回归通过，
  `commands=2 launches=2 events=2 completion_words=8 errors=0 overflow=0`；编译仍有
  一条 `TFIPC` 未连接端口提示。VCS 日志位于 `/tmp/nmaforge-sg-verify.THmQ8i/` 和
  `/tmp/nmaforge-cdc-path-verify/`。
- 顶层 `Reset_sync04` 和四条双时钟 `Ac_conv04` 仍未结案。FIFO SVA/仿真是补充证据，
  SpyGlass 结构报告中的 Gray 检查保持禁用，不据此声明 CDC sign-off。

## 2026-11-29 双时钟 command-path 最终复核

- 使用 SpyGlass V-2023.12-SP1 执行
  `cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh dual_cdc`。
  `cdc/cdc_setup` 为 0 Error、0 Warning、13 Info；
  `cdc/cdc_verify_struct` 为 0 Error、4 Warning、96 Info，SpyGlass exit 0。
- 结构 goal 报告 `Unsynchronized clock domain crossings=0`、`Convergences=0`。
  4 条剩余告警全部是 `Ac_conv04 Control Bus Gray Encoding`，报告消息为
  `Gray encoding check:DISABLED`，对应四条 FIFO 同步 Gray bus：
  `command_fifo.rd_gray_wr1`、`command_fifo.wr_gray_rd1`、
  `completion_fifo.rd_gray_wr1`、`completion_fifo.wr_gray_rd1`。
- `gray_signals` 和精确 `cdc_filter_coherency` gate 已用于该 goal。当前项目改用
  GuideWare 接受的 `distributed_fifo yes`，替代旧的 `enable_fifo` 参数；本次报告的
  waived-message 数为 0，不能把 waiver 视为 Gray 检查已通过。
- 复核过程中发现 reset testbench 在单侧 reset 释放的同步器重灌注窗口触发了
  `ai_async_fifo_sva.sv` 的 stage-order assertion。已在 verification-only SVA 中加入
  每个本地时钟域的两拍 warm-up 条件，未改变 FIFO RTL。随后执行
  `cd dv/subsystem/top_smoke/sim && make ai_async_fifo ai_async_fifo_random
  ai_async_fifo_reset ai_ctrl_compute_cdc AI_SEED=12345`，基础 FIFO、随机 FIFO
  （accepted=256/received=256）、reset corner case 和 wrapper 均通过。
- 这些 4 条告警是当前许可证/方法学下 Gray encoding 高级检查未启用的工具覆盖限制，
  不是对 FIFO 安全性的证明。RTL Gray 编码、二级同步、指针稳定性和 full/empty
  解码由 `dv/block/cdc/assertions/ai_async_fifo_sva.sv`、FIFO 随机/复位测试及
  独立 command-path 回归覆盖。该结果仍不构成 CDC sign-off。

## 2026-11-28 P1/P2 后续收敛

- 在当前工作树使用 SpyGlass V-2023.12-SP1 执行
  `cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint`。
  结果为 0 Fatal、0 Error、**359 Warning**、4 Info，waiver 0；
  `python3 check_lint_baseline.py a8_static/ai_accel_top/lint/lint_rtl/spyglass_reports/moresimple.rpt lint_baseline.json`
  报告 `baseline=397; increases=0`。
- 计算 cluster 保留七路单引擎 busy 端口，在 `ai_accel_top` 重建 packed
  `engine_busy` 视图，避免删除 top smoke/UVM 依赖的层次化状态；本项没有改变
  dispatcher 的 bit ordering。
- `ai_unsigned_divider` 和 `ai_integer_sqrt` 移除 SFU 未消费的通用 `busy`、
  `remainder` 输出，内部运算时序和 quotient/root/done/error 接口保持不变。
- 矩阵 array 的三个 selected 输出接入 `ai_tensor_matrix_core` 的真实 lane0
  写回路径，保留 standalone array 验证端口；本项消除了 3 条 W528。
- `ai_compute_spad_mux` 直接使用已归一化的 integer candidate，消除了原先的
  integer 位选告警，未改变 owner 选择顺序。
- 当前 W528 只剩 `cmdq_desc_base`、`doorbell_pulse`、`launch_task_id`，它们被
  top smoke/UVM 的层次化 SVA 或验证逻辑引用，暂不删除。DMA outstanding/highwater
  和 CNM benchmark 输出仍分别属于非等价内部统计、非顶层 ABI，暂不接入寄存器。
- `cd dv/subsystem/top_smoke/sim && make ai_smoke` 通过，日志含 `TEST PASS`。
  `cd dv/block/compute/matrix/sim && make core-random-test` 通过，日志含
  `MATRIX_CORE_RANDOM_PASS cases=18 faults=35 ... seed=20261021`。
- `cd dv/subsystem/top_smoke/sim && make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`
  通过，日志含 `TEST PASS`；`cd dv/block/compute/sfu/sim && make
  random-latency-test SEED=20261021 OUT_DIR=/tmp/nmaforge_sfu_cleanup_20261128`
  通过，日志含 `SFU_RANDOM_LATENCY_PASS cases=64 ...`。

本轮仍未批量改写 `W415a`、`InitValUsingNBA`、`W426`、`SepStateNextLogic`，
也未把剩余有意保留接口建立为 waiver；359 条 warning 仍是回归上限，不代表
warning closure 或 lint sign-off。

### 双时钟 command-path 复核

- 撤回了 `ai_ctrl_compute_cdc` 中“仅 stage 为空才读 FIFO”的试验，恢复
  `command_fifo_rd_ready = !command_stage_valid || compute_cmd_ready`，因为试验
  没有减少 CDC findings，并阻止消费与回填同拍发生。独立 LFSR 测试台修改保留。
- VCS V-2023.12-SP1 的非对称宽度测试（CMD=1024、CPL=256、各 16 项）在试验版
  和恢复版均通过，ordered scoreboard errors=0。相同 seed 下仿真结束时间分别为
  695 ns 与 485 ns；日志为 `/tmp/nmaforge_cdc_width_before_run.log` 和
  `/tmp/nmaforge_cdc_width_restored_run.log`。
- 现有命令
  `make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset ai_ctrl_compute_cdc AI_SEED=12345`
  通过；随机 FIFO 检查 256 次写入/读取，reset 与 128-bit wrapper 检查也通过。
  `ai_async_fifo_random` 现将 `ai_async_fifo_sva.sv` 一并编译，随机回绕期间执行
  Gray 编码、单比特变化、指针保持、二级同步和 full/empty 解码断言。
  `make ai_async_fifo_random AI_SEED=12345` 通过，accepted=256/received=256。
  独立 `cdc_command_path.f` 回归通过：2 commands、2 launches、2 events、8 completion
  words、0 errors/overflow。该 testbench 编译仍输出 `TFIPC` 未连接端口提示。
- 回滚后的 `PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash
  ./run_spyglass_a8.sh dual_cdc` 结果为 setup 0 Error / 1 Warning / 13 Info，
  structural 0 Error / 7 Warning / 96 Info，unsynchronized crossings=0、
  convergence=5。7 条结构 warning 分解为 1 条 `Ac_conv01`、4 条 `Ac_conv02`
  （Gray encoding check disabled）和 2 条 `Reset_sync04`。没有 waiver；Gray 编码、
  复位释放与跨 FIFO 读握手汇聚仍需证明或有针对性的工具建模后再关闭。

## 2026-11-28 RTL 清理复跑

- 在隔离工作树 `/tmp/nmaforge-lintcdc-verify.s2bZjl` 使用 SpyGlass V-2023.12-SP1，
  执行 `PATH="$SPYGLASS_HOME/bin:$PATH" bash ./run_spyglass_a8.sh lint`：
  0 Fatal / 0 Error / **390 Warning** / 4 Info，waiver 0。相对 397 条基线减少
  7 条，规则/文件维度无新增；基线文件保留为 397 的回归上限。
- 清理项：`ai_tensor_matrix_core` 将 vector index 经两位返回值函数转换，消除
  2 条 `MatchFuncArgWidth`；dispatcher 删除未读的 completion 第二级 next-index
  实例及其信号，并直接使用 validator 的 `is_macro`，减少 1 条 `W287b` 和
  2 条 `W528`；CNM bank-local 控制器保留内部 busy 状态、移除 parent 未读取的
  busy 输出，减少 1 条 `W528`；SFU 删除只写不读的 `m_size_r`，减少 1 条 `W528`。
- `launch_task_id` 汇总 mux 曾试删，lint 显示 `W528` 从汇总信号转移到两个源信号，
  且按 rule/file 基线成为新增项，因此保留现有 mux。该处理遵循无新增告警的门槛。
- 同一隔离工作树执行 `PATH="$SPYGLASS_HOME/bin:$PATH" bash
  ./run_spyglass_a8.sh cdc`：setup 0 Error / 0 Warning / 9 Info；结构检查
  0 Error / **1 Warning** / 37 Info，unsynchronized crossing 0、convergence 0。
  唯一 warning 为 `Reset_sync04`，指出 `aresetn` 在同一 `aclk` 域由
  `spad_arbiter_u.accept_error_d` 与 `compute_spad_mux_u.response_owner_valid_d_r`
  两处同步。未改 reset 行为，也未 waiver；SPEC 尚未定义 reset release 时序，
  该项继续待接口/复位契约确认。
- 最终 RTL 在隔离工作树回归：`make ai_cnm_signoff PYTHON=python3` 与
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 均 exit 0，smoke、CNM A2、
  A3 GEMM 与 SPAD arbitration 检查通过。dispatcher 执行
  `make parallel-uvm-regress PARALLEL_OUT=/tmp/nmaforge_parallel_cleanup_20261128
  PARALLEL_SEEDS='20261024 20261025 20261026'`，三 seed 均通过且 UVM
  warning/error/fatal 为 0。SFU 执行
  `make random-latency-test SEED=20261021
  OUT_DIR=/tmp/nmaforge_sfu_cleanup_20261128`，64 cases 通过。
- 主要日志：
  `/tmp/nmaforge-lintcdc-verify.s2bZjl/dv/spyglass/a8_static/ai_accel_top/lint/lint_rtl/spyglass.log`、
  `/tmp/nmaforge-lintcdc-verify.s2bZjl/dv/spyglass/a8_static/ai_accel_top/cdc/cdc_verify_struct/spyglass.log`、
  `/tmp/nmaforge-lintcdc-verify.s2bZjl/dv/subsystem/top_smoke/sim/ai_accel_smoke.log`、
  `/tmp/nmaforge-lintcdc-verify.s2bZjl/dv/subsystem/top_smoke/sim/ai_cnm_a2_gemv_bench_run.log`、
  `/tmp/nmaforge-lintcdc-verify.s2bZjl/dv/subsystem/top_smoke/sim/ai_tensor_a3_gemm_bench_run.log`、
  `/tmp/nmaforge-lintcdc-verify.s2bZjl/dv/subsystem/top_smoke/sim/ai_spad_arb_run.log`、
  `/tmp/nmaforge_parallel_cleanup_20261128/run_20261024.log` through `run_20261026.log`、
  `/tmp/nmaforge_sfu_cleanup_20261128/run.log`。

## 2026-11-28 后续收敛（未完成）

环境、顶层和缩小 RAM 的限制与下节相同；以下均是隔离目录中的工作树结果，
不是固定 SHA 或 sign-off。

- `PATH="$SPYGLASS_HOME/bin:$PATH" bash ./run_spyglass_a8.sh lint`：
  0 Fatal / 0 Error / **397 Warning** / 4 Info，无 waiver；相对本轮起点
  410 条减少 13 条，规则/文件基线比较无新增。报告与日志位于
  `/tmp/nmaforge-lint-final3-uQCdur/`，仓库基线已更新到 397 条。
- 删除 cluster 中 6 个不使用的旧单端口响应输入，顶层和旧 formal wrapper
  实例同步移除对应连接；每个引擎继续使用已有的 `engine_core_*` 响应。
  六处 group 比较显式扩展至 32 bit，处理 `W362` 的比较宽度。
  **此举不扩大 group 或 FIFO 元数据：ARRAY_SIZE 达到 64 时的 3-bit
  编码上限仍未解决，不能据此声称该参数配置受支持。**
- `set_option define_cell_sim_depth 14` 用于展开 matrix 16384-bit mux，
  `FLAT_504` 在单独 CDC 试验中消失；未通过关闭规则或 waiver 达成。
- 最终配置另在 `/tmp/nmaforge-cdc-final2-dkQj4R/` 执行
  `PATH="$SPYGLASS_HOME/bin:$PATH" bash ./run_spyglass_a8.sh cdc`：
  setup 为 0 Fatal / 0 Error / 0 Warning / 10 Info；结构检查为
  0 / 0 / 1 / 37，0 unsynchronized crossing、0 convergence。唯一 warning 为
  `Reset_sync04`；日志 `cdc.log`，无 waiver。`FLAT_504` 已从两项 goal 消失。
- 剩余 lint：W415a 145、InitValUsingNBA 124、W426 56、W287b 27、
  SepStateNextLogic 21、W528 19、MatchFuncArgWidth 2、AsyncResetOtherUse 1、
  W216 1、W240 1。所有剩余项仍需按实例审查；397 是回归上限而非豁免。
- `doorbell_pulse` 与 `cmdq_desc_base` 虽不参与综合结果，但被 top smoke 和
  top UVM 的 SVA 层次引用，不可简单删除。DMA 模块内的 outstanding 输出未接，
  寄存器实际使用 `ai_perf_monitor` 的计数；两者复位/清零语义尚未完成等价
  验证。CNM 六个事件输出已显式空连接并注明不属于顶层 ABI。未批量豁免这些项。
- mux 的 `candidate` 改成小位宽及将循环索引改成 vector 的试验导致新增
  W415a/W480，已撤回，保留原 W216；不能用告警迁移冒充修复。
- 独立导出目录 `/tmp/nmaforge-verify-followup-JgIV67/` 中，
  `make ai_cnm_signoff PYTHON=python3` 和
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345` 均 exit 0 且 `TEST PASS`
  （`signoff-final2.log`、`seeded-final2.log`）；VCS 输出一条工具的
  `LOOP-REROLL-ENABLED` 优化提示。此前 mux 试验版的 `parallel-uvm-regress`
  三 seed 均 PASS、UVM warning/error/fatal 为 0；该试验版后来已撤回。
- 同一隔离目录 `make ai_async_fifo ai_async_fifo_random ai_async_fifo_reset
  ai_ctrl_compute_cdc AI_SEED=12345` 四项 PASS（`cdc-sim.log`）。
  reset 测试在单侧复位后要求双侧协调复位以清除旧 epoch；该有限仿真不证明
  Gray 总线物理约束，也不证明任意独立复位时的数据完整性。
- 旧 cluster formal wrapper 在 VCS elaboration exit 0，但有 `TFIPC`：它没有
  连接现有 `engine_core_*` 输入；本次仅同步删除失效端口关联，未修改 formal
  假设或完成证明。需要重建端口模型、审查时钟/响应约束并重跑证明，不能把
  本次 elaboration 当作 formal 通过（`formal-elab.log`）。
- 双时钟 CDC 的 5 个 convergence、Gray 检查禁用及两个 Reset_sync04 尚无
  足够证据结案。需要可用的 Gray 检查/约束、同步器和复位协议的针对性证明；
  这里不为其创建笼统 waiver。顶层 Reset_sync04 也仍待路径和 reset release
  约束逐项确认。

## 2026-11-28 lint/CDC 工作记录（未收敛）

- Rocky Linux 8.10 / SpyGlass V-2023.12-SP1；`ai_accel_top`，`VCS` 行为 RAM，
  `SPAD_WORDS_PER_BANK=256`，`mthresh=16385`。这些结果不覆盖产品完整容量 SRAM。
- 使用独立临时目录复制 `dv/spyglass` 配置并链接当前 RTL，执行
  `PATH="$SPYGLASS_HOME/bin:$PATH" bash ./run_spyglass_a8.sh lint`。
  修改前复现 0 Fatal / 0 Error / 416 Warning / 5 Info；修改参数逻辑表达式后
  为 0 / 0 / 410 / 5，未使用 waiver。报告与日志在
  `/tmp/nmaforge-sg-final-odsOs3/`；工作树证据，非固定 SHA。
- 基线按规则和源文件统计，新规则/数量增长会失败。410 条是回归上限，
  并非逐条审核或豁免。剩余 W415a 145、InitValUsingNBA 124、W426 56、
  W287b 27、SepStateNextLogic 21、W528 19、W240 7、W362 6、
  MatchFuncArgWidth 2、FLAT_504 1、AsyncResetOtherUse 1、W216 1。
- 在 Git HEAD 导出的独立目录覆盖本次 matrix RTL 后，执行
  `make ai_cnm_signoff PYTHON=python3` 和
  `make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`，均 exit 0；包含 smoke
  的日志分别为 `/tmp/nmaforge-verify-cHUov3/signoff-final.log`、
  `/tmp/nmaforge-verify-cHUov3/seeded-final.log`，均有 `TEST PASS`。
- 同一隔离目录执行 `PATH="$SPYGLASS_HOME/bin:$PATH" bash
  ./run_spyglass_a8.sh cdc`：setup 0 Fatal / 0 Error / 1 Warning / 9 Info；
  struct 0 / 0 / 2 / 37，0 unsynchronized crossing、0 convergence。
  `FLAT_504` 表示 16384-bit mux 的逻辑评估不完整；`Reset_sync04` 指向
  `accept_error_d` 与 `response_owner_valid_d_r`，复位路径尚未完成归类。
  日志为 `/tmp/nmaforge-sg-final-odsOs3/cdc-final.log`。
- 独立双时钟工程执行 `PATH="$SPYGLASS_HOME/bin:$PATH" bash
  ./run_spyglass_a8.sh dual_cdc`：setup 0 Fatal / 0 Error / 1 Warning /
  13 Info；struct 0 / 0 / 7 / 96，0 unsynchronized crossing、5
  convergence。四条 `Ac_conv02` 显示 Gray encoding check DISABLED，另一条
  `Ac_conv01` 涉及两组 FIFO 同步信号的汇聚；另有两条 `Reset_sync04`。
  必须验证 Gray 编码与汇聚以及各域复位关系后才能逐项处置；工具 exit 0
  不代表 CDC 收敛。日志位于 `/tmp/nmaforge-sg-dual-obrqG9/dual.log`。
- `W362` 涉及多个 group/请求元数据的固定宽度，不应只扩大一个计数器；
  `W287b`、`W528`、重叠赋值和复位用途尚需逐项对照 ABI 与时序审查。
  暂未创建批量 waiver，也没有宣称 lint 或 CDC sign-off。

## 历史运行（2026-10-20）

- 环境：Rocky Linux 8.10，SpyGlass V-2023.12-SP1
- 命令：`cd dv/spyglass && PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint`
- 顶层：`ai_accel_top`；lint-only 覆盖 `ai_accel_top.SPAD_WORDS_PER_BANK=256`
- 结果：exit 0；0 Fatal、0 Error、305 Warning、4 Info；waiver 0
- 报告：`dv/spyglass/a8_static/ai_accel_top/lint/lint_rtl/spyglass_reports/moresimple.rpt`

此轮在 `ai_command_processor` 的 dependency-timeout 结果参数处显式零扩展
16-bit event mask，消除了两条 `MatchFuncArgWidth` 告警；对应 CP 单 seed、top
smoke、20-case seeded top 均通过。剩余 warning 分类如下：

| 规则 | 数量 | 当前处置 |
|---|---:|---|
| `STARC05-2.2.3.3 InitValUsingNBA` | 124 | 默认赋值与条件更新共存；需逐块确认优先级和互斥关系，不批量改写。 |
| `W415a` | 124 | 同一 always 块多次赋值；优先审查 DMA、命令处理和寄存器接口。 |
| `W287b` | 27 | 实例输出未连接；逐项确认有意丢弃、预留接口或真实漏接。 |
| `STARC05-2.11.3.1 SepStateNextLogic` | 20 | 单进程 FSM 风格告警；需要编码政策 disposition 或逐项处理。 |
| `W528` | 8 | 赋值但未读取；确认死逻辑或保留接口后处置。 |
| `STARC05-1.3.1.3 AsyncResetOtherUse` | 1 | DMA reset 用途分类；结合 reset contract 与 CDC/RDC 结果审查。 |
| `W240` | 1 | 行为级 Scratchpad `resetn` 未使用；存储阵列不依赖 reset。 |

合计 305。另有 4 条 Info。`MatchFuncArgWidth` 在本轮报告中为 0。
该运行仍是 lint 工具执行证据，不代表 warning closure 或 sign-off。CDC 同日结果为
setup 0 error/0 warning/9 infos；结构检查 0 error/1 `Reset_sync04` warning/37 infos，
unsynchronized crossing 与 convergence 均为 0。RDC 在 clean pushed SHA `ff1e3bb`
停于 `Ar_resetcross01` 约 3:49 后终止，没有 RDC 结果。完整记录见
[`A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md`](../../docs/archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md)。

## 历史运行记录（2026-09-17）

- 日期：2026-09-17
- 环境：Rocky Linux 8.10，SpyGlass V-2023.12-SP1
- 命令：`cd dv/spyglass && ./run_spyglass_a8.sh lint`
- 顶层：`ai_accel_top`
- 结果：exit 0；`0 Fatal、0 Error、408 Warning、4 Info`
- waiver：0
- 报告：`a8_static/ai_accel_top/lint/lint_rtl/spyglass_reports/moresimple.rpt`

本次运行以 `VCS` 选择行为级 Scratchpad，并仅对 lint 覆盖
`ai_accel_top.SPAD_WORDS_PER_BANK=256`。这是避免 SpyGlass 展开 512 KiB 行为级
数组而 OOM 的分析配置；产品 RTL 默认 32768 words/bank 未改变，不可将该结果解释为
完整容量 SRAM 的功能或综合验证。

## 历史 warning 分类（2026-09-17）

| 规则 | 数量 | 含义与处置 |
|---|---:|---|
| `STARC05-2.2.3.3` | 156 | 顺序块默认赋值后条件覆盖；与 W415a 大量重叠。优先检查同周期多条件是否互斥，不批量机械改写。 |
| `W415a` | 125 | 同一 always 块对寄存器多次赋值。DMA、命令处理、寄存器接口优先做功能审查。 |
| `W426` | 51 | task 修改模块级寄存器。当前为可综合测试/控制编码风格；逐模块重构需配套回归。 |
| `W287b` | 25 | 实例输出未连接。逐项核实有意丢弃、预留接口或真实漏接；真实漏接列为 P1。 |
| `STARC05-2.11.3.1` | 19 | 单进程 FSM。可综合但不符合该风格规则；避免在验证闭环期一次性转换全部 FSM。 |
| `W528` | 17 | 信号赋值但未读取。检查死逻辑、状态残留和保留接口后再删除。 |
| `WRN_1024` | 10 | 对已 signed 操作数重复 `$signed`。仅在定点参考和饱和边界回归覆盖下清理。 |
| `W216` | 3 | integer loop index 使用位选。低风险风格项；改类型可能使规则迁移，暂保留。 |
| `W240` | 1 | 行为级 Scratchpad `resetn` 未使用；存储阵列不依赖 reset，接口为 XPM/行为模型共用。 |
| `STARC05-1.3.1.3` | 1 | 异步 reset 被工具分类为其他用途。DMA 对应块是标准 `posedge clk or negedge resetn`，交由 CDC/RDC 和 reset contract 处置。 |

合计 408。另有 4 条 Info：`W528`、`ElabSummary`、`DetectTopDesignUnits`、
`CMD_param03` 各 1 条。

## 已消除问题

- Scratchpad 四处 `!|` 语法错误。
- fabric 的 `desc_rready`、`dma_rready` 端口方向错误。
- performance monitor 将同步 clear 放进异步敏感列表的问题。
- 未定义 `VCS` 导致错误选择 XPM 分支的问题。
- 完整行为级 Scratchpad 数组造成的 `SYNTH_5273`、`ErrorAnalyzeBBox`、4 个
  `W123`：采用 lint-only 深度参数覆盖解决工具容量问题，未 waiver 规则。
- burst planner 比较宽度和 descriptor FSM 常量宽度共 3 条低风险 warning。

## 验收边界

当前 lint 已达到零 Fatal/Error，但尚未 warning closure。完成 closure 需要：所有
W287b/W528 和重叠赋值项完成功能审查；其余项目落入经评审的编码政策或窄范围
waiver；CDC/RDC 与相关 VCS 回归有可复现结果。Advanced CDC/RDC license 未覆盖的
规则必须单独记录，不能写成 sign-off pass。

## 2026-11-29 当前工作区复核（已被最终复核更新）

- 上一轮报告为 351 Warning / 4 Info，并记录了 DMA/CNM 观测端口的未连接状态。
  该状态已由本节上方的最终复核取代。当前报告为 343 Warning / 3 Info，
  `W287b=0`、`W528=0`，`W426=56`。

2026-09-17 的 CDC 结构验证识别 1 clock、1 reset，报告 0 Fatal/Error、10 Warning、
36 Info，未同步 crossing=0、convergence=0。RDC 在 `Ar_resetcross01` 展开约 11 分钟
后达到 15.4 GiB RSS，为避免 WSL OOM 被中止；将 RDC-only 深度降至 16 后仍在同一
规则增至 10.1 GiB，证明瓶颈不是 Scratchpad 深度。RDC 尚未完成，不能宣称通过。
