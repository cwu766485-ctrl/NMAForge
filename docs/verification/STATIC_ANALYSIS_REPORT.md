# NMAForge RTL 静态分析报告

## V1.7 当前状态（2026-12-04）

本节是唯一的当前结果，产品配置见[产品基线](../PRODUCT_BASELINE.md)。后续各节均为**历史记录**，
其中的“当前”“最终”指各节自己的日期，计数不适用于 V1.7。

环境为 SpyGlass V-2023.12-SP1，在 commit `ac761b9a0caed09228edb990b95c253cb12d8066` 的干净导出上运行
`dv/spyglass/a8_static.prj`（`GuideWare/2023.12/block/rtl_handoff`、`VCS` 行为 RAM、仅供分析的
`SPAD_WORDS_PER_BANK=256`）。

| Goal | Fatal | Error | Warning | Info | 判定 |
|---|---:|---:|---:|---:|---|
| Product `lint/lint_rtl` | 0 | 0 | **1** | 3 | 另有 40 条 warning 由 `a8_lint_waivers.swl` 豁免；基线为 0，`run_spyglass_a8.sh lint` **退出码为 1**，lint 未清零 |
| Product `cdc/cdc_setup` | 0 | 0 | 0 | 9 | 约束与 elaboration 完成 |
| Product `cdc/cdc_verify_struct` | 0 | 0 | 0 | 55 | 单时钟域结构检查 |
| Product `rdc/rdc_verify_struct` | 0 | 0 | 0 | 49 | 单复位域结构检查，`report_all_reset_cross no` |

**未关闭的 lint 项：** `STARC05-1.3.1.3 AsyncResetOtherUse`。工具在
`rtl/compute/cnm/ai_bank_local_controller.v:84` 报告，实际端点是
`rtl/compute/kv/ai_kv_cache_engine.v:163` 的 `source_word_r_reg[0].EN`。`source_word_r` 在带异步复位的
过程块中写入，但没有复位赋值，因此 `aresetn` 进入其使能逻辑。需要修改 RTL 或经评审后精确豁免；本轮只更新
文档，未处理。

**与更新日志的差异：** `docs/project_update_log.md` 中 commit `5ba77892` 的条目写为 0 warning。本机当日保留的
报告和本次重跑均为 1 条 warning，以本节为准。`run_spyglass_a8.sh all` 不执行基线检查，不能用它的退出码判断
lint 是否通过。

**边界：**

- 这是 pre-layout RTL 结构证据，不是 lint/CDC/RDC sign-off。未覆盖 512 KiB 行为阵列、SRAM 宏或网表。
- `aresetn` 同步释放是集成侧契约，本分析不验证集成侧电路。
- 双时钟实验路径最近一次运行为 2026-11-30（第 2 节），V1.7 上未重跑。CDC RTL 未变，但该 filelist 中的
  descriptor validator 与 command processor 已变化。
- [`lint_disposition.csv`](../../dv/spyglass/lint_disposition.csv) 记录 v1.5 的处置，尚未按 V1.7 的 40 条豁免更新。

## 历史记录

## 历史 v2 候选复查（2026-11-05，source/test SHA `410b81d`）

VCS 候选回归完成后，使用 SpyGlass V-2023.12-SP1 对当前 A8 project
重新执行 lint。命令为
`PATH="$SPYGLASS_HOME/bin:$PATH" bash dv/spyglass/run_spyglass_a8.sh lint`
（从仓库根目录执行）。结果：exit 0、0 errors、465 warnings、5 infos、0
waivers。Lint 工具执行通过，但没有达到 warning closure。完整摘要和报告副本在
`/tmp/nmaforge_v2_410b81_static_eda.tar.gz`，SHA-256
`178d3267e55304a0c173a9fc89facd547fb7926b516c3c672e1e9ed710dfab60`。

本次 warning 分布：`W415a` 160、`STARC05-2.2.3.3` 141、`W426` 56、
`W287b` 27、`STARC05-2.11.3.1` 22、`W528` 20、`STARC05-2.1.3.1` 11、
`STARC05-2.1.4.5` 11、`W240` 7、`W362` 6，以及
`STARC05-1.3.1.3`、`W216`、`W486`、`FLAT_504` 各 1。`W415a` 与
`InitValUsingNBA` 有重叠，不可将 rule count 当成互斥缺陷数。当前 Matrix
宽度项和 `FLAT_504` 均保留待审，未 waiver。

同候选脚本 CDC 尝试在 `cdc_setup` 无新输出运行 6m10s 后被终止，exit 143；
因此当前 CDC 是 **NOT_RUN**。RDC 在 180 秒上限内推进到 `Ar_resetcross01`
（规则 385/478、约 6.1 GB RSS）后退出码 124，无 RDC 结论。此前同日完成的
结构 CDC 报告仍标出一个 `Reset_sync04` 和一个 `FLAT_504`，但不冒充本次重跑。
其 RTL/约束定位与 disposition 见
[`NMAFORGE_V2_ASIC_READINESS.md`](../archive/verification_history/NMAFORGE_V2_ASIC_READINESS.md)。

## 历史 v2 候选复查（2026-11-05，source/test SHA `145363d`）

当前 v2 RTL/test 候选为 `145363ddff5141177421ee7429fc65f78834830d`，
使用 SpyGlass V-2023.12-SP1 对公开 A8 project 复跑：

| Goal | 结果 | 当前判定 |
|---|---|---|
| lint/lint_rtl | 0 errors、465 warnings、5 infos；exit 0 | 分析执行完成；warning closure 未完成 |
| cdc/cdc_setup | 0 errors、1 warning、9 infos | Setup 有 warning，未 sign-off |
| cdc/cdc_verify_struct | 0 errors、2 warnings、37 infos；unsynchronized crossings=0，convergences=0 | 结构证据；`Reset_sync04` 和 `FLAT_504` 未关闭 |
| rdc/rdc_verify_struct | 180 s timeout，停在 `Ar_resetcross01` | **NOT_RUN**；无 RDC 结论 |

这次检查发现 `ai_parallel_compute_dispatcher.v`、
`ai_tensor_matrix_array.sv` 和 `ai_compute_spad_mux.v` 在 `a8_rtl.f` 中有列出，
但最初未被 `a8_static.prj` 读取。修正 SpyGlass project source list，并将仅供
分析的 `mthresh` 设为 16385 后，lint 已消除 black-box/unsynthesized 错误；
没有修改产品 RTL 或屏蔽规则。完整工具、命令和边界见
[`NMAFORGE_V2_ASIC_READINESS.md`](../archive/verification_history/NMAFORGE_V2_ASIC_READINESS.md)。

Lint/CDC 的完整 RTL view 仍是当前 project 的 256-word/bank 行为 RAM 配置，
不是 512 KiB SRAM 宏映射、综合或物理 sign-off。SpyGlass reports 和数据库
保留在本机忽略目录，没有提交。

## 1. 历史范围与结论（2026-11-30，v1.5）

本报告覆盖 `ai_accel_top` 的公开 SpyGlass project `dv/spyglass/a8_static.prj`、
双时钟实验路径 `dv/spyglass/cdc_dual_clock.prj` 以及补充 VC Formal 数据保持证明
`dv/block/cdc/formal/run_cdc_datahold.tcl`。当前结论仍是 **pre-layout / pre-signoff RTL evidence**
（未替换私有 Foundry SRAM macro 与后布局网表）。

2026-11-30 的最终收敛复跑结果为：
- Product Top `lint/lint_rtl`：**0 Fatal、0 Error、0 Reported Warning**（21 条经审查的单进程 FSM `STARC05-2.11.3.1` 由零通配符 `a8_lint_waivers.swl` 精确豁免，`lint_baseline.json` 已锁定为 `0`）；
- Product Top `cdc/cdc_verify_struct`：**0 Error、0 Warning**；
- Product Top `rdc/rdc_verify_struct`：**0 Error、0 Warning**（`report_all_reset_cross no` 排除 32,768 个无复位行为级 SRAM 寄存器，验证单复位域无跨复位域违例）；
- Dual-Clock `cdc/cdc_verify`：**`Ac_conv01 = 0`、4/4 `Ac_conv04` PROVED、2/2 `Ac_cdc01a` PROVED、0 Failed**，2 条有界 `Ac_datahold01a` 由 VC Formal V-2023.12-SP2 **12/12 无界 `PROVEN` + 6/6 `COVERED`** 补充闭环；
- Dual-Clock `rdc/rdc_verify_struct`：**0 Error、0 Warning**（保留 `report_all_reset_cross yes`，仅对两块无复位 FIFO 存储阵列设置精确 `reset_filter_path`）。

## 2. 历史运行（2026-11-30，v1.5）

环境为 Rocky Linux 8.10、SpyGlass V-2023.12-SP1、VCS V-2023.12-SP1_Full64、VC Formal V-2023.12-SP2。
Product Top 项目使用 `GuideWare/2023.12/block/rtl_handoff`、`VCS` 行为 RAM 与 `SPAD_WORDS_PER_BANK=256`
分析参数（仅用于静态分析规模控制，不构成全容量综合或流片签核配置）。

| Goal / Flow | 结果 | 当前判定 |
|---|---|---|
| Product `lint/lint_rtl` | 0 Fatal、0 Error、**0 Reported Warning**、21 Waived（0 regex/wildcard）、3 Info；`lint_baseline.json = 0`，`increases=0` | **RTL Lint 零上报收敛完成** |
| Product `cdc/cdc_verify_struct` | 0 Error、**0 Warning**、37 Info；unsynchronized crossings=0，convergences=0 | **单时钟 CDC 清零（`filter_unused_synchronizer` + `SPEC_ZH.md` 复位契约）** |
| Product `rdc/rdc_verify_struct` | 0 Error、**0 Warning**、31 Info（50s，`report_all_reset_cross no`） | **单复位域 RDC 清零** |
| Dual-Clock `cdc/cdc_verify_struct` | 0 Error、4 `Ac_conv04`（`DISABLED`，工具结构模式限制）、`Ac_conv01=0` | **已由 `cdc_verify` 4/4 `PROVED` 覆盖** |
| Dual-Clock `cdc/cdc_verify` | 0 Error、`Ac_conv01=0`、**4/4 `Ac_conv04` PROVED**、**2/2 `Ac_cdc01a` PROVED**、2 `Ac_datahold01a` 有界无反例 | **Gray/快慢保持全证明；数据保持由 VC Formal 12/12 无界证明闭环** |
| Dual-Clock `rdc/rdc_verify_struct` | 0 Error、**0 Warning**、84 Info（15s，`report_all_reset_cross yes` + 2 条 FIFO `mem` `reset_filter_path`） | **双时钟 RDC 清零** |
| VC Formal `run_cdc_datahold.tcl` | **12/12 Assertions `PROVEN`（均 `non_vacuous`）+ 6/6 Covers `COVERED`**（`DEPTH=16`，1-bit 位切片模型） | **双时钟 FIFO 数据保持无界形式化闭环** |

回归验证全部在最终 RTL 上通过：`make ai_cnm_signoff`（`TEST PASS`）、`make ai_run AI_RANDOM_CASES=20 AI_SEED=12345`
（`TEST PASS`，精确对齐 `686.29 us`）、`dv/block/cdc/sim`（`shell_run` / `command_path_run`）、
`ai_async_fifo*` / `ai_ctrl_compute_cdc` / `ai_dma_run`、`fp`（`add-test` / `dot-uvm-test`）、
`matrix`（`core-random-test`）、`control` UVM、`dma` UVM、`parallel-uvm-regress`（3 seeds，21/21 engine pairs，0 UVM error/fatal）
以及 `dv/uvm/sim` `make uvm_compile`。详细台账见 [`dv/spyglass/lint_disposition.csv`](../../dv/spyglass/lint_disposition.csv)
与 [`dv/spyglass/cdc_disposition.csv`](../../dv/spyglass/cdc_disposition.csv)。

### 运行命令

```bash
cd dv/spyglass
bash ./run_spyglass_a8.sh lint
bash ./run_spyglass_a8.sh cdc
bash ./run_spyglass_a8.sh rdc
bash ./run_spyglass_a8.sh dual_cdc
bash ./run_spyglass_a8.sh dual_rdc
vcf -batch -f ../block/cdc/formal/run_cdc_datahold.tcl
```

## 3. 历史运行（2026-10-20）

环境为 Rocky Linux 8.10、SpyGlass V-2023.12-SP1。lint/CDC 在当前工作树运行；
工作树包含 `rtl/control/queue/ai_command_processor.v` 中一处显式零扩展修正，
该修正去掉了两条 `MatchFuncArgWidth` warning。只对 SpyGlass 分析使用
`ai_accel_top.SPAD_WORDS_PER_BANK=256`，避免展开完整行为级 Scratchpad；该参数
不是产品配置，也不构成功能或综合验证。

| Goal | 结果 | 当前判定 |
|---|---|---|
| lint/lint_rtl | 0 error，305 warnings，4 infos；exit 0 | **工具执行通过；warning closure 未完成** |
| cdc/cdc_setup | 0 error，0 warning，9 infos | **setup 通过** |
| cdc/cdc_verify_struct | 0 error，1 `Reset_sync04` warning，37 infos；unsynchronized crossings 0，convergence 0 | **结构结果；reset 告警与高级规则仍 open** |
| rdc/rdc_verify_struct | 停在 `Ar_resetcross01` 约 3:49，无 CPU 活动；进程被终止，无报告 | **无结果；未 sign-off** |

lint 和 CDC 命令：

```bash
cd dv/spyglass
PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint
PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh cdc
```

RDC 的停滞记录来自 clean pushed SHA `ff1e3bb`；之后的零扩展修正没有改动 reset 路径。
该次尝试不能算作 pass、fail 或 license error。完整结果、源版本边界和日志路径见
[2026-10-20 验证记录](../archive/verification_history/A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md)。

## 4. 运行入口

```bash
cd dv/spyglass
./run_spyglass_a8.sh lint
./run_spyglass_a8.sh cdc
./run_spyglass_a8.sh rdc
```

以下是 2026-08-10 保存结果，仅作历史记录；当前状态见本文开头的 V1.7 一节：

## 5. 历史结果摘要（2026-08-10）

| Goal | 已有证据 | 当前判定 |
|---|---|---|
| lint/lint_rtl | 0 error，414 warnings，4 infos；SpyGlass exit code 0 | **历史工具执行结果，非当前计数** |
| cdc/cdc_setup | project/elaboration 完成 | **setup evidence** |
| cdc/cdc_verify_struct | 1 clock、1 reset；scalar/vector crossings 均 0；unsynchronized crossings 0 | **结构 CDC 通过；高级规则未执行** |
| rdc/rdc_verify_struct | 未见结构 crossing 结果；存在 2 个 license errors | **未 sign-off** |

### 5.1 历史 lint 重点告警

- `MatchFuncArgWidth`：`rtl/compute/ai_tensor_sfu_core.v:408`，32-bit 表达式传给 64-bit `clamp_i32` 参数；列为 P0，需显式 signed 64-bit 中间量并做正/负饱和测试。
- `AsyncResetOtherUse`：DMA 数据寄存器路径使用 `aresetn` 的方式被报告；需明确 reset contract，或在 IP 边界实现同步释放。
- `Reset_sync04`：`rtl/memory/ai_spad_arbiter.v:155`，同一时钟域内 reset 被多次同步使用；需统一 reset strategy 或形成窄 waiver。
- `InitValUsingNBA`：180 条，主要是同一 sequential block 中默认赋值和状态更新共存，需逐模块审查，不能批量机械修改。
- `SepStateNextLogic`：20 条，多为单进程 FSM coding style；可作为项目规则 waiver，但必须记录 owner、理由和复审日期。
- `WRN_1024`：11 条，主要是冗余 `$signed` cast。
- `WarnAnalyzeBBox`：私有 SRAM stub 的预期 black-box 告警；公开行为模型与私有 macro flow 应分开管理。

### 5.2 CDC/RDC 限制

CDC 报告显示：

- 1 个用户时钟域 `aclk`、1 个异步低有效 reset `aresetn`；
- scalar/vector unsynchronized crossing 均为 0；
- functional CDC convergence/glitch 项为 0；
- `Reset_sync04 = 1`，不能忽略。

高级规则 `Ac_unsync*`、`Ac_sync*`、`Ac_conv*`、`Ar_converge01` 等因
`Advanced_CDC` license 未运行；RDC 的 `Ar_resetcross01` 和
`Ar_resetcross_matrix01` 也因 license/`rdc_adv_checker` 未运行。故报告只能写成
“基础结构结果无 crossing，完整 CDC/RDC 尚未收口”。

## 6. V1.7 Closure 门槛

1. 修复或正式 disposition 剩余的 `AsyncResetOtherUse`，使 `run_spyglass_a8.sh lint` 退出码为 0；
2. 按 V1.7 的 40 条豁免更新 `lint_disposition.csv`，补齐理由、owner 和复审日期；
3. 在集成层验证 `aresetn` 同步释放契约；
4. 如继续使用双时钟实验路径，在 V1.7 RTL 上重跑 `dual_cdc`、`dual_rdc` 与 VC Formal 数据保持证明；
5. SRAM wrapper 确定后，用实际存储配置重跑 lint/CDC/RDC，并保存 summary、waiver 与 commit。

在上述条件满足前，不能使用“lint 0 error，因此 CDC/RDC 通过”作为 sign-off 表述。

