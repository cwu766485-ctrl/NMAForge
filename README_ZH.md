# NMAForge —— AXI4 近存张量加速器

[English README](README.md) · [架构说明](docs/architecture/ARCHITECTURE.md) ·
[中文规格](docs/spec/SPEC_ZH.md) · [产品基线](docs/PRODUCT_BASELINE.md) ·
[验证计划](docs/verification/VPLAN.md) ·
[文档索引](docs/README_ZH.md)

> **简短描述：** 基于 AXI4、banked scratchpad 与命令队列的可综合数字近存张量加速器 IP。

NMAForge 是一个可综合的、全数字近存张量加速器 IP。它**不是**模拟 CIM：乘加和
控制逻辑均为数字电路；“近存”的含义是把 tile 放进四 bank scratchpad，并让部分
计算、地址生成和局部累加靠近存储 bank 执行，以减少 DDR 往返。

## 核心架构

- 32-bit AXI4-Lite 控制面，128-bit AXI4 数据主口。
- 默认 512 KiB（4 × 128 KiB，可参数化为 128/256 KiB）的四 bank scratchpad；`ai_spad_arbiter` 是唯一仲裁入口，控制面优先。
- CMDQ/CPLQ、片上/外部 descriptor、依赖 event、四 word 原子 completion、状态和 IRQ。
- DDR↔scratchpad DMA：1D、2D stride、gather、4 KiB 拆分、最多四笔 tagged read、
  RID/BID 响应归因、窄传输对齐和 abort drain。
- INT8 VDOT/GEMV/GEMM、16×16 物理 INT8 矩阵阵列（操作数仍采用 4×4 tile-major
  SPAD 布局）、bank-local CNM、定点 SFU、Conv3x3/DWConv primitive、KV-cache 地址生成。
- 用 descriptor primitive 组合 QKV、QKᵀ、causal Softmax、AV、residual/norm、FFN 的
  Transformer 微工作负载。

产品参数、源码 commit 和带日期的工具结果统一记录在
[`docs/PRODUCT_BASELINE.md`](docs/PRODUCT_BASELINE.md)。

## 已有证据与边界

- VCS 顶层 smoke 和 Transformer 微工作负载回归已通过。
- 顶层 UVM 平台（512 KiB 产品配置，V1.7 上记录）的 24 次运行回归通过，功能覆盖组全部命中；
  DUT 代码覆盖率与功能覆盖率**尚未收敛**。
- DMA 与 AXI-Lite control block UVM 回归通过（分别为 19 项和 9 项测试）。
- 单时钟产品顶层已运行 SpyGlass lint 与结构 CDC/RDC，属于 pre-layout RTL 证据；
  计数、豁免与限制见[静态分析报告](docs/verification/STATIC_ANALYSIS_REPORT.md)。
- Stand-alone compute cluster UVM 环境（[测试计划](dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md)）
  按 cluster feature 提取验证点，含边界和异常场景。124 次回归在 V1.7.2 RTL 上全部通过，
  4 个功能覆盖组均为 100%（DUT line/branch/FSM 覆盖 94.6/93.8/92.7%，尚未收敛）；共发现并修复
  9 个 RTL 缺陷。
- TSMC 28 nm **pre-layout** 综合（DC + PrimeTime 五 corner，理想时钟）：V1.7.1 在 250 MHz
  满足 setup；V1.7.2 的 400 MHz 配置（2.5 ns）不加 derate 时五个 corner 均满足 setup（r13，ssg −40 °C
  余量约为 0）；加 10% 平坦 derate 时约相当于 365 MHz。r13 不含 Matrix 修复 F8–F10。见 [`docs/verification/TSMC28_SYNTHESIS_REPORT.md`](docs/verification/TSMC28_SYNTHESIS_REPORT.md)。
- XCZU15EG 的 Vivado 与 bring-up 脚本在仓库中；完整上板仍依赖板卡拥有者私有的
  参考工程和实际硬件。

这不是 ASIC sign-off，也不是生产级 LLM serving 的声明。coverage closure、
全项目 formal、CDC/RDC 签核、布局布线与后布局 STA、LEC/DFT 和实板 workload
性能测量仍待完成。

## 目录

```text
rtl/       可综合加速器 RTL
dv/     smoke、block UVM、subsystem 测试和静态检查资料
dv/uvm/ 可复用 UVM agent 与顶层 UVM bring-up
sw/        ABI 头文件、mapper 与裸机 bring-up 源码
fpga/      公开 Vivado flow 与板级集成脚本
asic/      DC/PrimeTime flow 与实现占位（不含 foundry 数据）
filelists/ 以仓库根目录为基准的 RTL 源码列表
docs/      架构、规格、验证和公开发布说明
```

## 公开仓库边界

仓库不包含 PDK、SRAM macro model、timing library、厂商原理图/参考工程、bitstream、
波形、凭据或机器相关 EDA 配置。发布前请阅读
[`docs/PUBLIC_RELEASE.md`](docs/PUBLIC_RELEASE.md)。

为了保持软件 ABI 兼容，部分历史宏和文件仍带有 `CIMFORGE_*` 前缀；项目公开名称统一为
**NMAForge**。
