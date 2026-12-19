# Round 2 复现命令

固定提交 797b0efa6f57afaf4895e69c1cd990b69d0c669e，研究分支 research/nmaforge-v2.0-screening。原实验输入保存在 Linux home 的 nmaforge-v2.0/input，原始工具由外层和内层 ZIP 解压得到。

在已有独立研究 worktree 和已配置的 VCS Full64 环境下，使用新的研究批次目录，先重新展开两层 ZIP 并验证内包 SHA-256。以下为本轮实际使用的入口，每组独立编译，复现时 RUN 不得含有同名结果目录。

```bash
set -euo pipefail
LAB="$HOME/nmaforge-v2.0"
WT="$LAB/worktree"
RUN="$(mktemp -d "$LAB/runs/r2_repro_XXXXXXXX")"
BUNDLE="$RUN/tools"
mkdir "$BUNDLE"
python3 -m zipfile -e "$LAB/input/NMAForge_V2.0_Round2.zip" "$BUNDLE"
printf '%s  %s\n' 029def07787fe77e0f038dec3a9b74a8f16ac78b9d33f46c5b7ea719de7d68d5 "$BUNDLE/NMAForge_V2.0_Screening_Kit.zip" | sha256sum -c -
python3 -m zipfile -e "$BUNDLE/NMAForge_V2.0_Screening_Kit.zip" "$BUNDLE"
# 每组命令在本轮依次执行，jobs=2。
bash "$BUNDLE/run_arm.sh" "$WT" "$RUN" base 2
python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/audit_base" --only base
bash "$BUNDLE/run_arm.sh" "$WT" "$RUN" exact 2
python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/audit_exact" --only exact
bash "$BUNDLE/run_arm.sh" "$WT" "$RUN" k64 2
python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/audit_k64" --only k64
bash "$BUNDLE/run_arm.sh" "$WT" "$RUN" roll 2
python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/audit_roll" --only roll
python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/summary"
```

每个变体的 run.json 保存底层 runner 与 collector 参数，compile_command.json 保存实际 VCS 编译指令，cases.json 保存四个 seed 参数。stdout.log 为功能与遥测依据，run.log 为 VCS 原始日志。完整轨迹与编译产物留在本机批次目录。

## 结项后的原样重放

原始 run_arm.sh 要求研究分支 HEAD 正好等于 pinned SHA。结项提交新增研究资料，因此可使用实验包的等价原始入口 rtl_focus.py 直接导出固定 SHA，不需要移动结项引用。使用上节的新 RUN/BUNDLE 解压和哈希校验步骤，然后执行

```bash
KIT="$BUNDLE/NMAForge_V2.0_Screening_Kit"
(cd "$WT" && sha256sum -c "$KIT/source.sha256")
for arm in base exact k64 roll; do
    set +e
    python3 -u "$KIT/rtl_focus.py" "$WT" "$RUN/$arm" "$arm" --seeds focus --jobs 2 --run 2>&1 | tee "$RUN/$arm.log"
    status=("${PIPESTATUS[@]}")
    set -e
    printf '%s\n' "${status[0]}" > "$RUN/$arm.rc"
    if [[ "${status[0]}" != 0 || "${status[1]}" != 0 ]]; then
        echo "$arm requires diagnosis; preserve original output"
        exit 1
    fi
    python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/audit_$arm" --only "$arm"
done
python3 "$BUNDLE/audit_round2.py" "$RUN" "$RUN/summary"
```

结项归档的三份 patch 已分别验证，从 pinned Matrix C 文件独立应用后的内容与对应 VCS 实测快照完全一致。补丁的空白上下文行按 Git 文本检查要求整理，应用结果哈希不变。
