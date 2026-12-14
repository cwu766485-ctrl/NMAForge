# lec/ — Formality 等价性验证

状态（2026-12-11）：**全芯片 LEC 还没有通过**。r15 和 r16（`7bad77d1`，DC
`-retime`）都卡在 SVF guide 处理阶段：r15 停在 98 %（138 条未处理、9 条拒绝），
`fm_shell` 用到 15 GB 并开始 swap，2 h 13 min 后按要求停掉；r16 停在 72 %。
难的 guidance 是 `datapath`（213 条）和 `multiplier`（287 条）。
`NMA_FM_TIMEOUT`（`verification_timeout_limit`）只限制 verify，管不到 SVF 阶段。
下一步是分模块 LEC。clock gating 网表要用 `verification_clock_gate_hold_mode low`，
`run.sh` 按 manifest 里的 `clock_gating=1` 自动设置。计划和验收标准见
[V1.8 执行计划](../../docs/exec-plans/active/v1.8-asic-lec-power.md) 第 2 节。

| 文件 | 内容 |
|---|---|
| `fm.tcl` | RTL（与 DC 同一份源列表 `asic/syn/scripts/rtl_list.tcl`、同样的 `NMA_PARAMS`、无 define）对 DC 网表，读 DC 写出的 SVF |
| `fm_hier.tcl` | 分层 / blackbox / 单子模块 LEC 入口（`asic/run.sh lec_hier <run>`），通过 `NMA_FM_HIER_MODE=generate\|run\|blackbox\|subdesign` 控制 |

## 用法

```sh
asic/run.sh lec <run>          # 例如 asic/run.sh lec r13_top_2p5ns_dc2p2_v172
```

- 网表、SVF 取自 `asic/out/<run>/netlist/ai_accel_top.{v,svf}`。
- Vt 组合和 DC corner 从 `asic/out/<run>/manifest.txt` 读（MVT 网表需要 LVT 库），
  显式设置 `NMA_VT`、`NMA_DC_CORNER` 时以环境变量为准。
- 可选：`NMA_FM_EFFORT`（`verification_effort_level`）、`NMA_FM_TIMEOUT`、`NMA_FM_CORES`、
  `NMA_FM_DP_EFFORT`（`verification_datapath_effort_level`）。
- DC 一侧：`dc.tcl` 在 `elaborate` 之后、`rename_design` 之前调用 `set_verification_top`
  （`hdlin_enable_hier_map`），顺序反了会报 GHM-003/005，SVF 不完整。
- Block 级：与 DC 一样用 `NMA_TOP=<module>`，例如
  `NMA_TOP=ai_tensor_sfu_core NMA_PERIOD_NS=4.0 asic/run.sh compile sfu_lec`，然后
  `NMA_TOP=ai_tensor_sfu_core asic/run.sh lec sfu_lec`。

## 输出

`asic/out/<run>/fm.log`，报告在 `asic/out/<run>/lec/`：`guidance.rpt`、`match.log`、
`unmatched.rpt`、`verify.log`、`status.rpt`、`failing.rpt`、`aborted.rpt`、
`unverified.rpt`、`datapath.rpt`、`black_boxes.rpt`、`summary.txt`。结果不是
SUCCEEDED 时保存 session `lec/fm.fss`，用于分层验证等后续调试。

结果行：

```
NMA_LEC run=<run> result=<SUCCEEDED|FAILED|INCONCLUSIVE> passing= failing= aborted= unverified= unmatched_ref= unmatched_impl=
```

`run.sh lec` 只在 `result=SUCCEEDED` 时返回 0。汇总成 Markdown：
`python3 asic/power/summarize.py asic/out/<run>`。

## 待确认（第一次 block 运行时检查）

- `passing/failing/aborted/unverified` 从 `report_status` 文本的 TOTAL 列解析，
  第一次运行后要对照 `status.rpt` 核对。
- `set_top -parameter` 使用与 DC `elaborate -parameters` 相同的写法
  （`ENABLE_CNM=0,ENABLE_MATRIX_B_CACHE=0,DMA_MAX_BURST_BEATS=32`）；若大量
  unmatched，先查参数是否生效。
