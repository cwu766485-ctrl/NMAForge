# benchmark/ — 分类索引

目录**暂未物理拆分**(原因见下)。按用途分类如下,新增内容请按此归类。

| 类别 | 现有内容 |
|---|---|
| compute_cluster(Cluster/Matrix 性能) | `compute_performance*`、`run_compute_performance.sh`、`summarize_compute_performance.py`、`compute_cluster_matrix_config_*`、`v2_*matrix*`、`v2_*cluster*`、`v2_p2_*`;文档在 [docs/compute_cluster/benchmark/](../docs/compute_cluster/benchmark/) |
| workloads(模型/负载) | `deit/`、`deit_official/`、`digits/`、`dual_model/`、`gpt2_compat/`、`gpt2_official/`、`gpt2_quality/`、`models/`、`representative/`、`transformer_ops/` |
| research(研究/历史实验) | `research/`、`tinynpu/`、`performance_dominance/`、`round9_runs_20261107/`、`shape_adaptive_*`、`architecture_v2_experiment_matrix.csv`、其余 `v2_*` 证据文件、`verification/` |

## 为什么没有移动

多个脚本用 `Path(__file__).parents[N]` 推导仓库根,或用 `ROOT / "benchmark" / "<name>"` 拆段拼路径。下沉一层会让深度和路径同时变化,文本替换改不全,也无法全部重跑验证。拆分前需逐脚本改成基于仓库根的路径并重跑。
