# NMAForge 文档索引

[English index](README.md) · [项目中文 README](../README_ZH.md)

## 当前设计与验证依据

| 主题 | 文档 |
|---|---|
| **V1.10 产品基线与发布** | [产品基线](PRODUCT_BASELINE.md) · [发布说明](release/RELEASE_NOTES.md) · [复现指南](release/REPRODUCIBILITY.md) · [发布清单](release/FINAL_RELEASE_MANIFEST.yaml) |
| 产品行为、寄存器 ABI 与数值契约 | [中文规格](spec/SPEC_ZH.md) · [English spec](spec/SPEC.md) · [混合精度 FP 规格](spec/FP_EXTENSION_SPEC_ZH.md) · [命名兼容](spec/NAMING_COMPATIBILITY.md) |
| RTL 所有权与数据流 | [架构说明](architecture/ARCHITECTURE.md) · [Compute Cluster](architecture/COMPUTE_CLUSTER.md) · [构建配置](architecture/BUILD_PROFILES.md) · [架构图与接口说明](architecture/diagram/architecture_findings.md) · [双时钟路径（实验）](architecture/CDC_DUAL_CLOCK_INTEGRATION_ZH.md) · [低功耗计划](architecture/SYSTEM_LOW_POWER_PLAN_ZH.md) |
| 五个 compute 验证组收敛情况 | [验证状态统计](verification/COMPUTE_ENGINE_STATUS.md) · [2026-10-21 运行记录](archive/verification_history/COMPUTE_ENGINE_BLOCK_VALIDATION_2026-10-21.md) |
| V1.10 验证收敛与追踪 | [验证汇总](verification/VERIFICATION_SUMMARY.md) · [需求追踪矩阵](verification/TRACEABILITY_MATRIX.md) · [覆盖率报告](verification/COVERAGE_REPORT.md) · [豁免与风险登记](verification/WAIVER_REGISTER.md) · [验证计划](verification/VPLAN.md) |
| ASIC 前端 PPA 与审计 | [ASIC PPA 汇总](asic/PPA_SUMMARY.md) · [Cluster PPA](verification/COMPUTE_CLUSTER_PPA_REPORT.md) · [GLS/DFT 报告](verification/V1.8_GLS_DFT_REPORT.md) · [V1.8 ASIC 清单](verification/V1.8_ASIC_RELEASE_MANIFEST.md) · [软件索引](software/README.md) |
| Lint、CDC/RDC 与综合证据 | [静态分析](verification/STATIC_ANALYSIS_REPORT.md) · [CDC disposition](verification/CDC_DUAL_CLOCK_DISPOSITION_ZH.md) · [RDC 状态](verification/RDC_STATUS_ZH.md) · [SpyGlass triage](../dv/spyglass/LINT_TRIAGE.md) · [TSMC28 综合（历史）](verification/TSMC28_SYNTHESIS_REPORT.md) · [综合前决策](verification/PRE_SYNTHESIS_DECISIONS.md) |
| 当前工作与下一步 | [执行前沿](exec-plans/active/execution-frontier.md) · [更新日志](project_update_log.md) |
| FPGA 板级 bring-up | [XCZU15EG 流程](verification/XCZU15EG_BRINGUP.md) |
| CNM 评估与研究 | [CNM 评估（英文）](architecture/CNM_EVALUATION.md) · [文献综述](architecture/Literature_Review.md) |
| 性能、项目经验与发布 | [性能/PPA 报告](architecture/PERFORMANCE_PPA_REPORT_ZH.md) · [项目经验](architecture/PROJECT_EXPERIENCE_ZH.md) · [公开发布指南](PUBLIC_RELEASE.md) · [Python 环境](PYTHON_ENVIRONMENT.md) |
| RTL 阅读与安全重构 | [RTL 指南](RTL_GUIDE.md) |

## 目录结构

| 目录 | 内容 |
|---|---|
| `spec/` | 规范性行为、ABI 与数值契约 |
| `architecture/` | RTL 结构、架构图与架构研究 |
| `verification/` | 当前计划、RTM、状态与静态分析报告 |
| `verification/history/` | [带日期的运行记录](archive/verification_history/README.md)，是证据而非当前状态 |
| `benchmark/`、`design/`、`research/` | 仍被后续文档或原始数据引用的性能、设计与研究报告 |
| `exec-plans/` | 当前执行前沿与归档计划 |
| `compute_cluster/` | [Compute Cluster 文档入口](compute_cluster/README.md)(索引) |
| `signoff/` | [签核证据索引](signoff/README.md)(预布局,非最终签核) |
| `archive/` | [历史材料入口](archive/README.md) |

当前配置与工具状态以
产品基线为准，需求处置以 RTM 为准，不要把较早的运行快照当成最新结论。

## 常用验证入口

除特别说明外，从仓库根目录运行：

| 范围 | 命令 |
|---|---|
| 五个 compute 验证组 | `make -C dv/subsystem/tensor_datapath/sim cluster_regress` |
| Top smoke | `make -C dv/subsystem/top_smoke/sim ai_smoke` |
| Top seeded regression | `make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345` |
| Control UVM | `make -C dv/block/control/sim uvm_regress` |
| DMA UVM | `make -C dv/block/dma/sim uvm_regress` |
| 顶层 UVM 平台与 DUT-only 覆盖率 | `make -C dv/uvm/sim uvm_p2_dut_cov_regress` |
| SpyGlass | `cd dv/spyglass && ./run_spyglass_a8.sh all` |

长时间回归前确认工具与 license 可用，并把仿真、coverage 和 EDA 生成物放在源码树之外。
