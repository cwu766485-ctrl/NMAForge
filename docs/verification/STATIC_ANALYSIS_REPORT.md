# NMAForge RTL 静态分析报告

## 1. 范围与结论

本报告覆盖 `ai_accel_top` 的公开 SpyGlass project `dv/spyglass/a8_static.prj`，
以及仓库中保存的 lint、CDC、RDC 运行结果。当前结论仍是 **pre-sign-off evidence**。
2026-11-29 的最终 lint 复跑为 343 条 warning，单时钟 CDC 为一条
`Reset_sync04` warning，双时钟 command-path 为四条 Gray encoding warning。
高级 CDC 检查、RDC 和 warning closure 仍未 sign-off。

## 2. 当前运行（2026-11-29）

环境为 Rocky Linux 8.10、SpyGlass V-2023.12-SP1。命令在当前工作树执行，lint
项目使用 `current_methodology`、`VCS` 行为 RAM 和 `SPAD_WORDS_PER_BANK=256`；该
参数只用于分析规模控制，不构成功能或综合配置。

| Goal | 结果 | 当前判定 |
|---|---|---|
| lint/lint_rtl | 0 error，343 warnings，3 infos；exit 0；基线 397，`increases=0` | **工具执行通过；warning closure 未完成** |
| cdc/cdc_setup | 0 error，0 warning，9 infos | **setup 通过** |
| cdc/cdc_verify_struct | 0 error，1 `Reset_sync04` warning，37 infos；unsynchronized crossings 0，convergence 0 | **reset 告警与高级规则仍 open** |
| dual_cdc/cdc_setup | 0 error，0 warning，13 infos | **setup 通过** |
| dual_cdc/cdc_verify_struct | 0 error，4 `Ac_conv04` warnings，96 infos；unsynchronized crossings 0，convergence 0 | **Gray encoding check disabled；仍 open** |

本轮 P1/P2 复核已将 DMA live outstanding/highwater 接到显式 top-level 观测端口，
并保留 CNM 六个 benchmark counter 的 compute-cluster 观测路径。当前报告中的
`W287b` 和 `W528` 均为 0。剩余 343 条 warning 为 `W415a=141`、
`InitValUsingNBA=124`、`W426=56`、`SepStateNextLogic=21` 和
`AsyncResetOtherUse=1`，仍需逐项功能与时序审查。

回归检查 `cd dv/subsystem/top_smoke/sim && make ai_smoke` 通过并打印 `TEST PASS`。
本轮没有使用宽泛 waiver，也不据此声明 lint 或 CDC sign-off。详细逐项处置见
[`dv/spyglass/LINT_TRIAGE.md`](../../dv/spyglass/LINT_TRIAGE.md)。

### 运行命令

```bash
cd dv/spyglass
PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh lint
PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh cdc
PATH=/opt/Synopsys/spyglass/V-2023.12-SP1/SPYGLASS_HOME/bin:$PATH bash ./run_spyglass_a8.sh dual_cdc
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
[2026-10-20 验证记录](A10_DV_RUN_2026-10-20_CURRENT_SNAPSHOT_REFRESH.md)。

## 4. 运行入口

```bash
cd dv/spyglass
./run_spyglass_a8.sh lint
./run_spyglass_a8.sh cdc
./run_spyglass_a8.sh rdc
```

以下是 2026-08-10 保存结果，仅作历史记录；应以第 2 节的 2026-11-29 重跑结果作为当前状态：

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

## 6. Closure 门槛

1. 修复或正式 disposition P0/P1 lint 项；
2. 统一 `aresetn` 的 reset release 策略，并重新跑 CDC/RDC；
3. 在具备 `Advanced_CDC` 和 `rdc_adv_checker` 的环境重跑同一 project；
4. 对剩余 warning 建立窄 waiver（rule、instance/path、理由、owner、日期）；
5. 保存 lint/CDC/RDC summary、waiver 和版本/commit，确认 source list 一致。

在上述条件满足前，不能使用“lint 0 error，因此 CDC/RDC 通过”作为 sign-off 表述。

