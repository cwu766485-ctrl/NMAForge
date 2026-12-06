# RDC 状态记录

更新时间：2026-12-04

## V1.7 产品顶层状态

在 commit `ac761b9a0caed09228edb990b95c253cb12d8066` 的干净导出上运行
`cd dv/spyglass && ./run_spyglass_a8.sh rdc`（SpyGlass V-2023.12-SP1，`rdc/rdc_verify_struct`）：

```text
RDC final summary: 0 fatal, 0 error, 0 warning, 49 info
Reset domains:     1 (aresetn)
RDC sign-off:      not claimed
```

- 运行使用 `SPAD_WORDS_PER_BANK=256` 的行为 RAM 和 `report_all_reset_cross no`。后者不枚举 `aresetn` 到无复位
  SRAM 寄存器的路径，因此结果只说明单复位域内没有跨复位域违例。
- `aresetn` 必须由集成侧同步于 `aclk` 释放，产品顶层内部没有复位同步器。此契约未由本次 RDC 证明。
- 双时钟实验路径的 `rdc_verify_struct` 最近一次为 2026-11-30：0 error、0 warning、84 info；V1.7 上未重跑。

产品配置见[产品基线](../PRODUCT_BASELINE.md)，完整结果见[静态分析报告](STATIC_ANALYSIS_REPORT.md)。

## 当前设计时钟事实

产品 top 目前只有 `aclk`。AXI-Lite、AXI4 master、DMA、scratchpad、compute cluster、completion writer 和 performance monitor 均连接到该时钟；双时钟 FIFO 实验路径未接入产品 top。

## 关闭条件

1. 在集成层验证 `aresetn` 同步释放，或给出 recovery/removal 时序证据。
2. SRAM wrapper 确定后，用实际存储配置重跑 RDC。
3. 若产品引入第二个时钟或复位域，先更新 SGDC 意图，再重跑 CDC/RDC。
4. 只从文本报告提取 violation、warning、waiver 和 rule summary，并记录 commit 与命令。

## 历史记录（2026-09-29，资源不足，无结果）

以下记录当时的运行，已被上面的结果取代。当时的项目设置会枚举全部无复位 SRAM 寄存器。

### 已确认

- 工具：SpyGlass V-2023.12-SP1
- Top：`ai_accel_top`
- 运行目录：`dv/spyglass/a8_static/ai_accel_top/rdc/rdc_verify_struct/`
- 约束：`dv/spyglass/a8_constraints.sgdc`
- 当前约束声明一个时钟域 `aclk` 和一个异步低有效复位 `aresetn`。
- `spyglass.log` 显示已加载 `clock-reset` policy，并执行 RDC 相关规则。

### 当时结论

2026-09-29 从正确目录执行 `./run_spyglass_a8.sh rdc`。许可证已成功获取，
RDC 进入第 385/478 条规则 `Ar_resetcross01`（reset crossing）后持续展开；
`check.Linux4` 运行约 14 分钟，RSS 峰值约 14.7 GiB，随后被 WSL/系统 OOM killer
终止（shell 显示 `Killed`，命令退出码为 1）。未形成可审计的最终
violation/message summary。因此当前状态是：

```text
RDC run artifact: available
RDC final summary: missing (resource terminated)
RDC RTL violation result: unknown
RDC sign-off: unresolved
```

不能将本次结果写成 `0 violation`，也不能把 OOM 归因于 RTL；它只证明当前全顶层
RDC 运行配置超过本机可用内存。2026-09-28 的 12 GiB 虚拟内存预算 run 与本次
未显式限额 run 都未产出 final summary。

本次命令为：

```bash
cd dv/spyglass
./run_spyglass_a8.sh rdc
```

环境为 SpyGlass V-2023.12-SP1、WSL 约 15 GiB RAM/4 GiB swap。CDC 在同一环境中
已完成 `cdc_setup` 和 `cdc_verify_struct`，两者均为 0 error / 0 warning；本条不
外推为 RDC PASS。后续需要设置显式内存/时限预算，并在更大内存主机或经站点应用
工程师确认的分层/拆分 RDC policy 下，获取 final summary。
