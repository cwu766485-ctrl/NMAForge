# NMAForge V2.2 RC1 候选评审与决策矩阵

- **基线提交 (`PIN`)**：`b6b5ec8276981c627ea4b1c92346a111a5e0d245`
- **输出目录 (`OUT`)**：`/home/ray/nmaforge-v2.0/runs/v22_r6_2iTB8GQ2`
- **日期**：2026-12-22

## 决策总表

| 决策项 | 判定 | 说明 |
|---|---|---|
| **V2.2 研究收口** | **可收口** | R5 数据流与 H1 融合在 16 组 2×2 对照中均满足精确可加分解（`interaction = 0`），38,304 拍 4 分项恒等验证闭环 |
| **RC1 候选交付** | **可交付（默认关闭）** | 分层补丁 `01..05` 可干净应用，`sw/` 零 `getenv`，176 唯一用例 `final_fail = 0`，Host C + Valgrind 零错误零泄漏，**独立空树重建 PASS（42/42 用例 0 周期偏差）** |
| **产品默认值** | **全部保持 OFF** | `AI_ENABLE_SFU_GELU_RQ` 及 R2/R3/R4/R5 所有选择开关默认关闭，旧软件/旧硬件零回退 |
| **`R5_X` (`effective=6`)** | **保留（显式开启）** | `free >= 106,580 B` 时省 `104,774` 拍（`-16.23% / -16.44%`）与 `144 KiB` DMA |
| **`transient_L` (`effective=4`)** | **仅安全回退** | `12,340 <= free < 106,580 B` 时仅省 `23,736` 拍（`-3.38% ~ -3.61%`），不达 5%，不得作为性能达标配置宣传 |
| **`R4_WEIGHT` 权重驻留** | **仅研究** | `N=1` mode 2 增加 `38` 拍；仅在 `N >= 2` 多帧会话摊销（`N=8` 省 `23.4% ~ 24.3%`） |
| **H1 (`AI_ENABLE_SFU_GELU_RQ`)** | **有条件重点保留（默认关闭）** | 主配置新软件独立省 `38,304` 拍（`-6.615% / -6.708%`），受限预算省 `39,168` 拍（`-5.458% ~ -5.813%`），OOC `+0.203%/+0.245%` 面积、Top `+0.0210%` 面积/+33 reg |
| **物理签核** | **PENDING** | 仅 pre-layout 证据，未做 CTS、多角综合与布线后 STA |
| **全模型能耗** | **UNKNOWN** | 缺乏与全模型窗口匹配的 ASIC SRAM 宏网表活动回标 |

## H1 有条件保留的开放项与退出条件

1. **兼容断言（阻塞默认开启）**：`dv/system/sw_validation/tests/c/sw_val_gate1_csr.c:17` 与 `dv/subsystem/top_smoke/tb/tb_ai_accel_smoke.sv:181` 均硬编码 `CAP2 == 0x00000fff`。打开 H1 后 `CAP2[12]=1` 使值变为 `0x17ff`（`asic_product`）或 `0x1fff`（`feature_full`）。因此产品默认必须保持 `AI_ENABLE_SFU_GELU_RQ` 关闭。
2. **冷角时序（SSM40）**：Full-Top 4.0 ns 5-corner PT STA 显示 `SSM40` 在 mode=0/1 均违例（`-0.634 ns / 20,124` 违例 vs `-0.630 ns / 19,808` 违例），根因为 DC 仅以 `SS125` 编译、未覆盖 28nm 低温反转。须在后续多角综合（MCMM）中闭合。
3. **Hold / Removal**：pre-layout 存在 `FFM40/FF125` reg→reg hold（`-0.049 ~ -0.052 ns`）与 `SS125/SSM40/TT25` `aresetn` removal 违例，须在 CTS 与复位约束完成后闭合。
4. **SpyGlass Lint**：Top `lint/lint_rtl` 存在 0 Fatal / 0 Error，但相对空基线 `lint_baseline.json=0` 仍有 mode=0 5 条 / mode=1 4 条未豁免 Warning（`FlopEConst` ×1、`STARC05-2.2.3.3` ×3、`W486` ×1），须在 tapeout lint closure 前逐条修复或签署窄范围豁免。
5. **覆盖率切片**：`ai_tensor_sfu_core` 在 H1-ON 定向切片下 line coverage 为 `20.56%`，若将 H1 合入主线，应补跑 legacy SFU 联合覆盖。
6. **独立重建状态**：**`PASS`**（`32/32` 源码哈希、`3/3` VCS 构建、`26/26` smoke、`16/16` main 与主实验 0 周期偏差，`interaction = 0`；详见 `independent_rebuild_verify.json`）。
