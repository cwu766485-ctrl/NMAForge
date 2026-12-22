# NMAForge V2.2 R6 独立复现指南

> 全部复现步骤仅依赖固定基线提交 `PIN = b6b5ec8276981c627ea4b1c92346a111a5e0d245`、本归档内的 `patches/01..05`、`research/v2.2/r6/` 及本机已安装的 Synopsys/GCC/Python/Valgrind 工具，**不回读任何历史 `OUT` 目录**。

## 1. 一键独立空树恢复与冒烟 / 主配对

```bash
unzip -q NMAForge_V2.2_R6_Feedback.zip -d /tmp/r6_bundle
bash /tmp/r6_bundle/replay.sh /path/to/git_repo_containing_PIN /tmp/r6_replay_out smoke
```

- `smoke` 模式会执行：`git worktree add --detach` -> 按 `PATCH_ORDER.txt` 逐层应用 `01..05` -> 拷贝 `research/v2.2/r6` -> `git diff --check` -> `sha256sum -c r6_source.sha256` -> Host C 严格构建与测试（`sw test`, `test_pack5`, `test_rc1_host`） -> `audit_pair.py --selftest` -> 3 个 VCS 构建（`hw_no_h1_clean`, `hw_h1_clean`, `hw_h1_probe`） -> `smoke`（26 项） -> `main`（16 项 2×2 clean/probe + `audit_pair.py`）。

## 2. 分阶段命令（`replay.sh` 与 `rc1_runner.py`）

- 仅主配对：`bash /tmp/r6_bundle/replay.sh <repo> <new_out> main`
- 完整回归 + 变异 + 审计：`bash /tmp/r6_bundle/replay.sh <repo> <new_out> regression`
- 全流程：`bash /tmp/r6_bundle/replay.sh <repo> <new_out> all`
- 断点续跑：`bash /tmp/r6_bundle/replay.sh <repo> <existing_out> resume`
- 定向单跑：`python3 -u <out>/worktree/research/v2.2/r6/rc1_runner.py regression --out <out> --only r6_boundary_c0`
- 定向编译：`python3 -u <out>/worktree/research/v2.2/r6/rc1_runner.py build --out <out> --builds hw_h1_clean`

## 3. 核验脚本

- `python3 <wt>/research/v2.2/r6/audit_pair.py --selftest` -> `selftest PASS`
- `python3 <wt>/research/v2.2/r6/mutation_r6.py <out>` -> 生成 `intentional_negative.json`
- `python3 <wt>/research/v2.2/r6/audit_r6.py <out>` -> 生成 `runs.csv`, `paired.csv`, `faults.csv`, `sessions_r6.csv`, `host_dut_r6.csv`, `sfu_summary_r6.csv`, `sfu_phases_r6.csv`, `h1_38304_decomp.json`, `audit_r6_summary.json`

## 4. Host C 与 Valgrind

```bash
cd <wt>
make -C sw test BUILD_DIR=../../host_sw
valgrind --leak-check=full --error-exitcode=1 <out>/host_sw/test_driver_mock
valgrind --leak-check=full --error-exitcode=1 <out>/host_sw/test_runtime_operators
valgrind --leak-check=full --error-exitcode=1 <out>/host_sw/test_models_bench
valgrind --leak-check=full --error-exitcode=1 <out>/test_rc1_host
```

*(注：`sw/Makefile` 会给 `BUILD_DIR` 前置 `./`，因此须使用相对路径如 `../../host_sw`。)*

## 5. 补丁依赖顺序

1. `01_v22_default_compat_and_selectors.patch` — `nma_regs.h` / `nma_operators.h`（API 与位定义）
2. `02_v22_dataflow_sw.patch` — `nma_ops_matrix.c` / `nma_ops_sfu.c` / `nma_model_tiny_{gpt2,vit}.c`（依赖 01）
3. `03_v22_h1_fusion_rtl_default_off.patch` — 6 个 RTL 文件（默认关闭，可单独应用于 `PIN`）
4. `04_v22_dv_uvm_validation.patch` — DPI/UVM/C 验证文件（依赖 01–03）
5. `05_v22_build_entry.patch` — `run_sw_regress.py` 新增默认关闭的 `--enable-sfu-gelu-rq`（依赖 03）

## 6. 独立重建验证状态

- 状态：**`PASS`**（`replay.sh <repo> $OUT/independent_rebuild/run smoke` 仅依赖 `PIN` 与 `stage_bundle.zip`：`32/32 r6_source.sha256 OK`、Host C 全过、`3/3` VCS 构建、`26/26 smoke` + `16/16 main` 与主实验 0 周期偏差，`interaction = 0`）。详见 `independent_rebuild_verify.json`。
