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

## Round 2–4 验证入口

Round 2 使用已审计的四组 focus 可执行文件和新的运行目录。保留原有
RTL、C 变体、checker 和仿真配置，仅变化 case/seed/guard。

```bash
LAB=/home/ray/nmaforge-v2.0
WT="$LAB/worktree-v2.1"
HIST="$(cat "$LAB/current_round2_run")"
FOCUS="$(cat "$LAB/current_v21_run")"
R2="$(mktemp -d "$LAB/runs/v21_round2_XXXXXXXX")"
python3 -u "$WT/research/v2.1/tools/run_round2.py" "$HIST" "$FOCUS" "$R2/replay" --jobs 4
python3 "$WT/research/v2.1/tools/audit_multiseed.py" "$R2/replay" "$R2/summary"
```

Round 3–4 的正常源码入口为 V2.1 工作树中的 SW Runtime 和既有
DPI/UVM runner。在同一套 asic_product 参数下编译一次，独立执行边界、
异常、预算、直接源码四格重放和 K256/Auto/Legacy 对照。
全部实验输出位于仓外。

```bash
R34="$(mktemp -d "$LAB/runs/v21_round34_XXXXXXXX")"
cd "$WT"
python3 -u dv/system/sw_validation/scripts/run_sw_regress.py \
  --profile asic_product --long-task --jobs 2 --out "$R34/direct" --cases \
  phase21_gemm:{0,1,2,3,4,5,6,7,8}:20261218 \
  phase8:{0,1,2,8,9}:20261218 gate7:{0,1,3}:20261218
python3 -u research/v2.1/tools/run_integrated.py "$WT" "$R34/direct" "$R34/full" --jobs 4 \
  --groups budget exact k64 roll roll_k64 k256 auto legacy
python3 -u dv/system/sw_validation/scripts/run_sw_regress.py \
  --profile asic_product --long-task --jobs 2 --out "$R34/recovery" --cases \
  phase21_gemm:{6,7,8}:20261218
python3 research/v2.1/tools/audit_integrated.py "$R34/full" "$R34/direct" \
  "$WT/research/v2.1/evidence/combo_cases.csv" "$R34/summary" --recovery "$R34/recovery"
```

实际直接源码编译清单与复核哈希分别保存在 Round 3–4 批次的
`source.sha256` 和 `recovery_source.sha256`。首次编译与恢复补验间
只改进了 phase21 恢复测试的旧 generation 检查，SW 产品源码相同。
普通 phase10 不带百位策略编码，保留 V1.11 legacy 行为；百位数字为
`nma_gemm_policy_t` 值，其余为原有 case/guard/threshold 选择。

Host 正常回归及内存检查：

```bash
build="$(realpath --relative-to="$WT/sw" "$R34/host_build")"
make -C "$WT/sw" test BUILD_DIR="$build"
valgrind --tool=memcheck --leak-check=full --show-leak-kinds=all \
  --errors-for-leak-kinds=all --error-exitcode=86 "$R34/host_build/test_runtime_operators"
```

### V2.1 Runtime 使用方法

完成 `nma_rt_init` 和 `nma_rt_configure` 后，可用
`nma_rt_set_gemm_policy(&rt, NMA_GEMM_ROLL_K64)` 启用经过验证的联合策略。
默认 `NMA_GEMM_LEGACY` 保持旧 K16、原 C 槽分配和旧容量预检行为。
显式策略 `NMA_GEMM_EXACT`、`NMA_GEMM_K64`、`NMA_GEMM_ROLL`、
`NMA_GEMM_ROLL_K64`、`NMA_GEMM_K256` 支持四格和长 K 对照。
`NMA_GEMM_AUTO` 使用 K64 上界及整除折半、Rolling C、精确容量预检。
优先保留已配置模式；M3 容量不足时尝试 M4，再尝试 M2；M4 容量不足时
尝试 M2。仅在尚未发起任何新 allocation 或 descriptor 的容量拒绝上
切换方案，调用者的 `rt.mode` 不变。所有尝试都失败时返回 RANGE。
策略切换要求有效且无在途任务、无已分配对象的 Runtime。
容量预算使用现有 `rt.spad.limit`，并由调用方在需要时保留末端 sentinel。

发生硬件错误或 timeout 后，Runtime 区域进入 fault 隔离，不能再次分配/
提交。通过 `nma_recover` 或 `nma_reset` 完成设备恢复，随后创建新的
Runtime context。设备 generation 改变后旧 Runtime context 无效。
