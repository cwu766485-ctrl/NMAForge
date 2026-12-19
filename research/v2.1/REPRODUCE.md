# V2.1 联合优化复现

研究分支 `research/nmaforge-v2.1-k-tiling-spad` 继承 V2.0 结项提交
`40cb5d15d879ad7fa49c3c407fab4d9a1d66070f`，产品源代码固定在
`797b0efa6f57afaf4895e69c1cd990b69d0c669e`。

`tools/rtl_focus.py`、`tools/run_host.py`、`tools/host_probe.c`、
`tools/source.sha256` 和 `tools/audit_round2.py` 原样保留 V2.0 的实验工具。
`tools/audit_combo.py` 复用原审计检查，增加联合候选源哈希及四格配对验收。
`patches/roll_k64.patch` 从固定 SHA 的 Matrix C 文件独立应用；禁止叠加三个单项补丁。
原始四格中的 Exact、K64、Roll 复用 V2.0 独立编译的原始日志并重新审计。

在 VCS V-2023.12-SP1 Full64、UVM 1.2 已配置的 Linux 环境执行以下命令。
实验输出使用新建的仓外目录。

```bash
set -euo pipefail
LAB=/home/ray/nmaforge-v2.0
WT="$LAB/worktree-v2.1"
R2="$(cat "$LAB/current_round2_run")"
KIT="$WT/research/v2.1/tools"
OUT="$(mktemp -d "$LAB/runs/v21_combo_XXXXXXXX")"
(cd "$WT" && sha256sum -c "$KIT/source.sha256")
python3 "$KIT/audit_round2.py" "$R2" "$OUT/v2_audit"
set +e
python3 -u "$KIT/rtl_focus.py" "$WT" "$OUT/roll_k64" roll_k64 --seeds focus --jobs 2 --run 2>&1 | tee "$OUT/roll_k64.log"
status=("${PIPESTATUS[@]}")
set -e
printf '%s\n' "${status[0]}" > "$OUT/roll_k64.rc"
test "${status[1]}" = 0
python3 "$KIT/audit_combo.py" "$R2" "$OUT" "$OUT/summary"
test "${status[0]}" = 0
```

每项为 phase10 case 6–9、seed 20261218、guard=1、DMA threshold=256 B。
RTL 配置为 asic_product、512 KiB 四 Bank、CNM=0、Matrix B cache=0、
DMA burst=32、long-task。动态工作区为 SPAD 高水位减 9,280 B，尾端
4 B guard 独立计入容量预算。原 checker 检查逐层、最终 logits、DMA、MAC、
descriptor/completion 生命周期及 guard。只有独立审计通过才计为 CHECKED。

V2.1 第一阶段验收后，进入评审节点。下一批使用原工具的 `--seeds all`
时包含本次 focus，后续统计应按 seed/guard/case 去重。

### Round 1A 直接链接实际 VCS 候选的 Host 验证

复用已完成的 Roll+K64 快照，进行容量/边界及内存检查。若 GCC 安装了
ASan 运行库，可使用 `--memcheck asan`。本机使用 Valgrind 3.22.0。

```bash
LAB=/home/ray/nmaforge-v2.0
WT="$LAB/worktree-v2.1"
RUN="$(cat "$LAB/current_v21_run")"
python3 "$WT/research/v2.1/tools/host_focus.py" \
    "$RUN/roll_k64/snapshot" "$RUN/host_focus_repro" --memcheck valgrind
```

实际命令源码与 VCS 编译候选哈希一致。24 项模型试验中 18 PASS、
6 个预期 RANGE，36 项独立 GEMM 检查通过，Memcheck 0 errors / 0 leaks。
