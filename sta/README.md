# sta/ — PrimeTime 静态时序分析(规划中)

状态:**目录占位,尚无已验证的 STA 结果。** 当前只有 DC 预布局综合证据,见 [TSMC28 综合报告](../docs/verification/TSMC28_SYNTHESIS_REPORT.md)。

规划子目录(有脚本和结果后再创建):`compute_cluster/`、`full_accel/`、`corners/`。
PDK、库和 SDC 私有文件留在仓库外(见 [syn/README.md](../syn/README.md))。

子目录约定:`common/`(共用约束/脚本)、`full_accel/`、`compute_cluster/`、`corners/`。当前运行中的综合/PT 任务使用 `syn/asic/scripts/pt.tcl`,任务结束前不迁移。
