# NMAForge V2.2 Round 6 实验与 RC1 候选评审报告

> **证据边界声明**：本报告所有周期均为 VCS/DPI-C/UVM 行为级仿真（含模拟 Host 与 AXI 延迟模型）实测值，不代表真实 PS 软件栈墙钟耗时；综合与 PrimeTime 报告均为 **pre-layout（零线载、理想时钟/复位、无 CTS）** 结果，**不构成物理签核**；全模型推理能耗为 **UNKNOWN**。所有 R2/R3/R4/R5/H1 开关在产品默认配置下**保持关闭**。

---

## 首屏结论（直接回答 5 项核心问题）

### 1. 继承了哪份 R5、缺了什么、哪些结论来自 R6 补测？

- **继承的 R5 输入**：`/home/ray/nmaforge-v2.0/runs/v22_r5_3DpMrWWZ/NMAForge_V2.2_R5_Feedback.zip`（`608,410,740 B`，实算 SHA-256 `9fc4f97636795bfc4beb6f85cd7a63d47a8d58f85506733b023a183185daa6f6`）。R6 启动脚本预检通过：4,699 成员、4,698/4,698 `contents.sha256` 校验通过、`crc_ok=true`、内嵌 R4 归档 SHA-256 与历史线索一致（`3a3ff0c361451a29855be40d2a8fc62de0a7113f49b5536c3a332f2d556ec284`）。执行路由为 **Row 1（R5 可复原且有可信结果）**。
- **还原核验**：在 `PIN = b6b5ec8276981c627ea4b1c92346a111a5e0d245` 新建 detached worktree 还原 R5 后，39/39 `r5_source.sha256` 通过；全部 **65 个 `.v/.sv/.svh` RTL 文件**（以及 `rtl_identity_proof.json` 记录的 66 项）与 R5 工作树字节一致（**R6 未修改任何 RTL**）。
- **R5 缺失项**：
  1. `sw/` 内仍残留直接 `getenv()` 调用（`nma_ops_matrix.c`、`nma_ops_sfu.c`），缺少显式布尔校验与统一 RC 选择 API；
  2. 仅依赖临时研究脚本/overlay，缺少分层可恢复补丁、`replay.sh` 与独立空树重建；
  3. 缺少多 seed（真实不同输入摘要）、`Guard=0`、`32 KiB / 24 KiB` 受限预算全 2×2 分离对照；
  4. 缺少临界容量 `±16 B` 回退测试、`stale X` 实时负例与 `4` 类隔离 ledger 变异验证；
  5. 缺少 `tb_fusion`、`top_smoke` H1-OFF/ON、H1-ON RTL 覆盖率、SpyGlass OOC/Top lint、全新 `4.0 ns / 2.5 ns` OOC DC+PT 及 **Full-Top 5-corner PT STA**。
- **来源标注**：下表与正文均按 **R6 实测** / **历史基线核对** / **代码静态证实** / **未知** 严格区分。其中全部 2×2 主配对、多 seed、`Guard=0`、受限预算、边界/负例、Host/DUT/SFU 子相位拆解、SpyGlass lint、OOC `4.0 ns / 2.5 ns` DC+PT、Full-Top 5-corner PT STA（网表来源于已验证 RTL 字节一致的 R5 DC 网表）均为 **R6 实测**。

### 2. 四格实测多少、谁最快、H1 在新软件上独立节省几拍、是否达 5%？

**主配置（R6 实测，`phase10` 506/507，`seed=20261218`，`Guard=1`，`threshold=256 B`，`M3/K256`，`asic_product`，`long-task`，`CNM=0`，`B cache=0`，`DMA burst<=32`，`CMDQ/CPLQ=65`，`batch=64`；clean 与 probe 周期 0 差异）**：

| 模型 | T00 (R4+旧SFU) | T01 (R4+H1) | T10 (R5+旧SFU) | **T11 (R5+H1，最快)** | H1 旧软件 (T00−T01) | **H1 新软件 (T10−T11)** | 数据流 (T01−T11) | 总收益 (T00−T11) | 交互量 I |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| **TinyGPT2** | `683,823` | `645,519` | `579,049` | **`540,745`** | `38,304` (`-5.6014%`, 达5%) | **`38,304` (`-6.6150%`, 达5%)** | `104,774` (`-16.2310%`) | `143,078` (`-20.9233%`, `1.2646×`) | **`0`** |
| **TinyViT** | `675,756` | `637,452` | `570,982` | **`532,678`** | `38,304` (`-5.6683%`, 达5%) | **`38,304` (`-6.7084%`, 达5%)** | `104,774` (`-16.4364%`) | `143,078` (`-21.1730%`, `1.2686×`) | **`0`** |

- **历史锚点核对（0 周期偏差）**：`R3 A0 = 738,139 / 724,799`、`R4 A6 = 683,823 / 675,756`、`R4 H1 = 645,519 / 637,452`、`R5 T10 = 579,049 / 570,982`、`R5 T11 = 540,745 / 532,678`。
- **5% 最低频率比**（`fnew/fold >= Cnew/(0.95*Cold)`）：在 R5 新软件上，H1 达到 **TinyGPT2 `0.983000`**、**TinyViT `0.982016`**（均 `< 1.0`，同频稳过 5%）；在 `budget32k/24k` 上 H1 省 **`39,168` 拍**（`-5.4580%` ~ `-5.8134%`，**全部 16 组 2×2 均达 5%**）。
- **默认 / 选配 / 回退差异（R6 实测，`seed=20261218`）**：
  - 产品默认（`hw_no_h1_clean` + `SEL_DEFAULT`）：GPT **`1,083,312`** / ViT **`1,067,677`**；
  - 旧软件 + 新硬件（`hw_h1_clean` + `SEL_DEFAULT`）：GPT **`1,083,312`** / ViT **`1,067,677`**（**0 周期差异**）；
  - 新软件 + 旧硬件（`hw_no_h1_clean` + `SEL_T11`）：打印 4 次 `[R4_FUSE_FALLBACK] requested=1 cap=0 reason=hw_cap_absent`，安全退回 **`579,049 / 570,982`**（精准对齐 `T10`）；
  - 显式 `NMA_V22_RC=off / sw / fused` 与对应显式环境变量完全一致（`1,083,312` / `570,982` / `540,745`）。

### 3. 哪些数据流策略按容量保留、删出候选或仅研究？最大系统/硬件损失是什么？

| 策略 | 适用容量条件（可用 free） | 实测收益（vs T01） | 判定 |
|---|---|---|---|
| **`R5_X` 完整片上衔接**（`effective=6`, wide-N + direct residual + resident LN） | `free >= 106,580 B`（默认 512 KiB 裕度充足，高水位 `52,180 / 51,876 B`） | `-104,774` 拍（`-16.23% / -16.44%`），DMA **`-144 KiB`**（读 `-96 KiB` + 写 `-48 KiB`） | **保留进入 RC1（显式开启）** |
| **`transient_L` 瞬态驻留**（`effective=4, transient=1`） | `12,340 B <= free < 106,580 B`（如 `32 KiB M3` / `24 KiB M4/AUTO`） | `-23,736` 拍（`-3.38% ~ -3.61%`），DMA 仅读 `-32 KiB`（**不达 5%**） | **仅作安全回退，不宣传达 5%** |
| **`R4_WEIGHT` 权重驻留**（mode 1/2） | `N >= 2` 多请求同权重会话（mode 2 高水位 `265,188 / 253,620 B`） | `N=1` mode 2 反而 **`+38` 拍**（冷帧 `+14` 拍）；`N=8` mode 2 vs mode 0 省 **`24.29%` GPT / `23.40%` ViT** | **仅研究（多帧场景）** |
| **`sw/` 直接 `getenv()`、默认开启任何开关** | N/A | 易受 `FLAG=0` 误触发且破坏旧基线/测试兼容性 | **删除出候选** |

- **最大可证实系统损失（R6 实测，`main_T11_probe_gpt_20261218`）**：`joint_idle = 242,617` 拍（占总拍数 **`44.9%`**；ViT 为 `237,027` / **`44.5%`**），对应模拟 Host 轮询/DDR 暂存（`host_poll = 249,510`、`host_ddr_write = 153,888`、`host_delay = 70,056`）。
- **最大可证实硬件损失（R6 实测，`main_T11_probe_gpt_20261218`）**：`sfu_busy = 155,921` 拍（占 `active_union = 298,128` 的 **`52.3%`**；ViT 为 `158,330` / **`53.6%`**），远大于 `matrix_busy = 41,864`（`7.7%`）与 `dma_busy = 75,615`（`14.0%`）；其中 **SFU 串行除法/开方等待（`div_wait + sqrt_wait`）合计 `28,005` 拍**（`0x39 Softmax P_SM_RECIP div_wait=15,104` 占 Softmax `50.9%`；`0x38 LN` 四阶段合计 `12,901` 拍占 LN `29.8%`），`rsp_wait` 合计 **`19,640` 拍**。
- **全模型能耗**：**UNKNOWN**（缺少与 `tb_nma_sw_validation` 匹配的 ASIC SRAM 宏网表活动回标；仅报告 DMA/SPAD/MAC 计数）。

### 4. 四项评审判定

| 维度 | 判定 | 依据 / 未闭环条件 |
|---|---|---|
| **研究收口** | **可收口** | 2×2 交互量 `I=0` 精确分离、38,304 拍 4 分项恒等验证、多 seed / Guard=0 / 受限预算 / 边界 / 故障 / 负例均闭合 |
| **RC1 候选交付** | **可交付（默认关闭、显式开启）** | 5 份分层补丁干净应用、`sw/` 零 `getenv`、176 唯一用例 `final_fail=0`、Host C + Valgrind 零错误零泄漏；**独立空树重建 PASS（42/42 用例 0 周期偏差）**；默认行为与 `PIN` 0 差异 |
| **H1（`AI_ENABLE_SFU_GELU_RQ`）** | **有条件重点保留（默认关闭）** | 全 16 组均过 5%（主配置 `-6.62%/-6.71%`，OOC 4.0ns `+0.203%` / 2.5ns `+0.245%`，Full-Top `+0.0210%` 面积/+33 reg）；**必须列明的条件/阻塞**：(1) 旧精确相等断言 `sw_val_gate1_csr.c:17` 与 `tb_ai_accel_smoke.sv:181` 在 `CAP2[12]=1` 时失败；(2) 全芯片 **SSM40 冷角 setup 两模式均违例（`-0.630/-0.634 ns`）**；(3) pre-CTS hold/removal 未闭合；(4) SpyGlass Top 4–5 条未豁免 Warning；(5) 全模型能耗 UNKNOWN |
| **物理签核** | **PENDING** | 仅 pre-layout（无 CTS、零线载、理想时钟/复位、SSM40 setup 违例与多角 hold/removal 未闭合） |

### 5. 路径、补丁顺序、压缩包、空间与下一轮唯一实验

- `OUT` = `/home/ray/nmaforge-v2.0/runs/v22_r6_2iTB8GQ2`
- `WT`  = `/home/ray/nmaforge-v2.0/runs/v22_r6_2iTB8GQ2/worktree`（detached HEAD at `PIN`）
- `PIN` = `b6b5ec8276981c627ea4b1c92346a111a5e0d245`
- **补丁顺序**（`$OUT/patches/PATCH_ORDER.txt`）：
  1. `01_v22_default_compat_and_selectors.patch`（`f055f4a4...`，3,671 B）
  2. `02_v22_dataflow_sw.patch`（`3277da8b...`，62,178 B）
  3. `03_v22_h1_fusion_rtl_default_off.patch`（`1a063956...`，15,328 B，6 RTL 文件）
  4. `04_v22_dv_uvm_validation.patch`（`9018c600...`，72,543 B）
  5. `05_v22_build_entry.patch`（`d4116e60...`，2,343 B）
- **最终归档**：`/home/ray/nmaforge-v2.0/runs/v22_r6_2iTB8GQ2/NMAForge_V2.2_R6_Feedback.zip`（SHA-256 见同目录 `Feedback.sha256`；Step 8 打包并完成字节一致性校验）。
- **磁盘空间（含独立重建峰值）**：`$OUT` 占用 **`8.4 GiB`**（`independent_rebuild` 约 `1.1 GiB`）；Linux `/` 剩余 **`529 GiB`**（已用 45%）；Windows 宿主 `C:\` 剩余 **`102 GiB`**（67%）、`E:\` 剩余 **`71 GiB`**（80%）。无大型波形（零 FSDB/VPD/VCD）。
- **下一轮唯一高价值实验及推翻条件**：
  - **实验**：在保持 RTL、容量、数据流完全不变的 `T11` 配置下，仅做 **软件侧非阻塞命令队列批提交与轮询解耦（Host CMDQ batching + decoupled poll）**，以区分当前 `joint_idle = 242,617` 拍（44.9%）究竟是 **模拟 Host 逐条轮询伪影** 还是 **真实 DUT 控制/同步序列化瓶颈**。
  - **推翻条件（Falsification）**：若批提交/轮询解耦在 `T11` 上节省 `< 50,000` 拍（`< 9.2%`），则推翻“Host 轮询为主导可消除项”假设，下一优先级转向 **SFU 串行除法/开方硬件加速**（`div_wait + sqrt_wait = 28,005` 拍，占 `sfu_busy` `18.0%`）。

---

## 一、输入核验、RTL 一致性与代码整理

- **历史现场保护**：未修改 `/home/ray/workspace/NMAForge`、`/home/ray/nmaforge-v2.0/worktree-v2.2` 或 `v22_r1..r5*`；未执行 `git commit/push/reset/clean/stash/worktree prune`。
- **R5 归档核验**（`r5_preflight.json`）：4,699 成员、解压总计 `3,844,205,144 B`、4,698/4,698 清单哈希校验通过、内嵌 R4 SHA-256 精确匹配。
- **RTL 字节一致性**（`rtl_identity_proof.json`）：65 个 `.v/.sv/.svh` RTL 文件（与 `rtl_identity_proof.json` 全集合 66 项）均与 R5 工作树逐字节一致。
- **工程化收敛（21 个跟踪修改文件 + 11 个 `research/v2.2/r6/` 独立工具）**：
  - `sw/include/nma_operators.h`、`sw/operators/nma_ops_matrix.c`、`sw/operators/nma_ops_sfu.c`：移除全部 `sw/` 内 `getenv()`（核验为 0 处），引入 `nma_r3_reuse_select/enabled`、`nma_r4_fuse_select/enabled`、`nma_r5_strategy`、`nma_v22_rc_select` 与 `[R5_SUMMARY]`/`[R4_FUSE_FALLBACK]` 计数器。
  - `dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c`：新增严格 `parse_env_bool` / `parse_env_uint_range` 与 `NMA_V22_RC` 预设，避免 `FLAG=0` 误触发；输出 `[V22_RC_POLICY]`。
  - `dv/system/sw_validation/tests/c/sw_val_phase6_models.c`：新增 `r6_fnv1a_bytes`（`[R6_INPUT_DIGEST]`）、`sw_val_run_r6_budget_boundary`（8 例）与 `sw_val_run_r6_neg_stale_x`（2 例）；初跑 `try01` 因未发起计算事务触发 UVM `[CLUSTER_MEMORY_EMPTY]`，后续补充 `r6_exec_vdot_sanity` 修复并重编 `hw_h1_clean` 重跑 `try02` 全绿（保留 `try01` 日志）。
  - `dv/system/sw_validation/scripts/run_sw_regress.py`：新增默认关闭的 `--enable-sfu-gelu-rq`。
  - 独立验证套件 `research/v2.2/r6/`：`audit_pair.py`、`rc1_runner.py`、`mutation_r6.py`、`audit_r6.py`、`package_r6.py`、`replay.sh`、`probe_r6.svh`、`test_rc1_host.c`、`test_pack5.c`、`tb_fusion.sv`、`math_vectors.py`。
  - 补丁 `01..05` 在 `PIN` 的纯净 `git archive` 解包树上逐层 `git apply --check && git apply` 验证，21 个修改文件与 `$WT` 字节完全一致，`git diff --check` 零告警。

---

## 二、2×2 消融、38,304 拍精确拆解与 SFU 子相位分析（R6 实测）

### 2.1 全 16 组 2×2 配对结果（`paired.csv`，全部 `interaction == 0`）

| 分组 | 模型 | T00 | T01 | T10 | T11 | H1 新软件节省 (%) | 达5% | 数据流节省 (%) | `min_freq_ratio_5pct` (H1 / Data) |
|---|---|---:|---:|---:|---:|---:|:---:|---:|---:|
| `main_clean_20261218` | GPT | 683,823 | 645,519 | 579,049 | 540,745 | 38,304 (`6.6150%`) | PASS | 104,774 (`16.2310%`) | `0.983000` / `0.881779` |
| `main_clean_20261218` | ViT | 675,756 | 637,452 | 570,982 | 532,678 | 38,304 (`6.7084%`) | PASS | 104,774 (`16.4364%`) | `0.982016` / `0.879617` |
| `main_probe_20261218` | GPT | 683,823 | 645,519 | 579,049 | 540,745 | 38,304 (`6.6150%`) | PASS | 104,774 (`16.2310%`) | `0.983000` / `0.881779` |
| `main_probe_20261218` | ViT | 675,756 | 637,452 | 570,982 | 532,678 | 38,304 (`6.7084%`) | PASS | 104,774 (`16.4364%`) | `0.982016` / `0.879617` |
| `seed_20261219` | GPT | 683,778 | 645,474 | 579,004 | 540,700 | 38,304 (`6.6155%`) | PASS | 104,774 (`16.2321%`) | `0.982995` / `0.881767` |
| `seed_20261219` | ViT | 675,711 | 637,407 | 570,937 | 532,633 | 38,304 (`6.7090%`) | PASS | 104,774 (`16.4375%`) | `0.982011` / `0.879605` |
| `seed_20261220` | GPT | 683,823 | 645,519 | 579,049 | 540,745 | 38,304 (`6.6150%`) | PASS | 104,774 (`16.2310%`) | `0.983000` / `0.881779` |
| `seed_20261220` | ViT | 675,606 | 637,302 | 570,832 | 532,528 | 38,304 (`6.7102%`) | PASS | 104,774 (`16.4402%`) | `0.981998` / `0.879576` |
| `guard0_20261218` | GPT | 675,561 | 637,257 | 571,581 | 533,277 | 38,304 (`6.7014%`) | PASS | 103,980 (`16.3168%`) | `0.982090` / `0.880876` |
| `guard0_20261218` | ViT | 667,618 | 629,314 | 563,638 | 525,334 | 38,304 (`6.7959%`) | PASS | 103,980 (`16.5228%`) | `0.981096` / `0.878708` |
| `budget32k_M3_c4` | GPT | 705,551 | 666,383 | 681,815 | 642,647 | 39,168 (`5.7447%`) | PASS | 23,736 (`3.5619%`) | `0.992161` / `1.015138` |
| `budget32k_M3_c5` | ViT | 697,484 | 658,316 | 673,748 | 634,580 | 39,168 (`5.8134%`) | PASS | 23,736 (`3.6056%`) | `0.991437` / `1.014678` |
| `budget24k_M4_c6` | GPT | 741,063 | 701,895 | 717,327 | 678,159 | 39,168 (`5.4603%`) | PASS | 23,736 (`3.3817%`) | `0.995155` / `1.017035` |
| `budget24k_M4_c7` | ViT | 732,769 | 693,601 | 709,033 | 669,865 | 39,168 (`5.5241%`) | PASS | 23,736 (`3.4221%`) | `0.994483` / `1.016609` |
| `budget24k_AUTO_c10` | GPT | 741,367 | 702,199 | 717,631 | 678,463 | 39,168 (`5.4580%`) | PASS | 23,736 (`3.3802%`) | `0.995179` / `1.017050` |
| `budget24k_AUTO_c11` | ViT | 733,120 | 693,952 | 709,384 | 670,216 | 39,168 (`5.5214%`) | PASS | 23,736 (`3.4204%`) | `0.994511` / `1.016627` |

- **多 Seed 输入摘要唯一性**：TinyGPT2（`20261218`: `0x6597a2a2`, `20261219`: `0x76fb16ec`, `20261220`: `0x8d0e8a96`）；TinyViT（`20261218`: `0xa54d271d`, `20261219`: `0xcf414e3b`, `20261220`: `0x1b378949`）。
- **DMA 字节账本（`R5_X` vs `R4`）**：
  - TinyGPT2：`dma_read 374,272 -> 275,968`（`-96 KiB`），`dma_write 123,904 -> 74,752`（`-48 KiB`），合计 **`-144 KiB`（`-29.60%`）**；SPAD 高水位 `43,956 -> 52,180 B`（`+8,224 B`）；命中 `wide=8, direct_res=8, resident_ln=9, fallbacks=0, fused_groups=32`（64 条 `0x3c`）。
  - TinyViT：`dma_read 372,480 -> 274,176`（`-96 KiB`），`dma_write 119,040 -> 69,888`（`-48 KiB`），合计 **`-144 KiB`（`-30.00%`）**；SPAD 高水位 `43,652 -> 51,876 B`（`+8,224 B`）。

### 2.2 `38,304` 拍精确拆解（`h1_38304_decomp.json`，4 组对比完全一致）

- **DUT 活动视角**：`32,832`（理想模块差，64×513 拍）+ `256`（额外 SFU busy，64×4 拍）+ `192`（额外 CP 控制面开销，64×3 拍）+ `5,024`（Eliminated joint idle，64×78.5 拍）= **`38,304` 拍**（`delta_matrix_busy = 0`, `delta_dma_busy = 0`；`identity_check_active_plus_idle = true`, `identity_check_4part = true`）。
- **Host 服务视角**：`poll 27,648 + delay 6,624 + ddr_write 2,048 + mmio_read 1,536 + cpl_head 448 = 38,304` 拍（消除 64 条独立描述符）。

### 2.3 `main_T11_probe_gpt_20261218` SFU 子相位拆解（`sfu_phases_r6.csv`）

| Opcode | 名称 | 总 busy 拍 | `spad_stall` | `rsp_wait` | `div_wait` | `sqrt_wait` | `draining` | 备注 |
|---|---|---:|---:|---:|---:|---:|---:|---|
| `0x38` | LayerNorm | 43,249 | 540 | 144 | 8,005 | 4,896 | 144 | `div_wait+sqrt_wait=12,901`（29.8%） |
| `0x36` | Requant | 37,512 | 36 | 7,424 | 0 | 0 | 89 | 89 次独立发射 |
| `0x39` | Causal Softmax | 29,696 | 0 | 256 | 15,104 | 0 | 256 | `P_SM_RECIP div_wait=15,104`（50.9%） |
| `0x34` | Residual | 24,600 | 0 | 8,184 | 0 | 0 | 8 | 8 次宽行发射 |
| `0x3c` | Fused GELU+RQ | 20,864 | 128 | 4,032 | 0 | 0 | 64 | 64 次融合发射（替代 64×`0x35`+64×`0x36`） |

---

## 三、全量回归、边界、会话、故障与负例审计

### 3.1 样本与尝试统计（`audit_r6_summary.json`、`runs.csv`）

| 指标 | 数量 | 说明 |
|---|---:|---|
| `total_attempts` | **188** | 含全部初次失败与重跑日志 |
| `unique_keys` | **176** | 独立测试用例键数 |
| `pass` | **174** | 含全部 56 `phase10`、28 `phase21_budget`、36 `r5_weight_model`、8 `r6_budget_boundary` (`try02`)、2 `r6_neg_stale_x` (`try02`) 等 |
| `expected_fail` | **2** | 隔离 live 负例 `neg_wrong_col_c8`、`neg_wrong_shift_c16` |
| `profile_mismatch_initial_fail` | **2** | `nontrans_{no_h1,h1}_gate1`（`asic_product` `ENABLE_CNM=0` 与 `sw_val_gate1_csr.c:17` 硬编码 `cap2==0x0fff` 冲突；未改原测试，已以 `cnm_disabled` 替代并通过） |
| `superseded_initial_fail` | **10** | `r6_boundary_c0..7`、`r6_neg_stale_x_c0..1` 的 `try01`（仅报 `CLUSTER_MEMORY_EMPTY`，无计算事务；已通过 `r6_exec_vdot_sanity` 修复并在 `try02` 全部 `UVM_ERROR=0` 通过） |
| `final_fail` | **0** | 所有 176 个唯一用例最终均达成预期结论 |
| `blocked` | **0** | 无阻塞项 |
| `mac_checks_passed` | **84** | 全部全模型运行满足 TinyGPT2 `3,538,944/3,538,944/0` 与 TinyViT `3,343,360/3,346,432/0` |

### 3.2 关键边界、会话与定向检查

- **临界容量 `±16 B`（`r6_boundary_c0..7` `try02`，`UVM_ERROR=0`）**：
  - `full_X` 精确阈值 `free=106,580 B`：`delta=0` -> `effective=6, transient=0`；`delta=-16 B`（`106,564 B`）-> 安全回退 `effective=4, transient=1`；
  - `transient_L` 精确阈值 `free=12,340 B`：`delta=0` -> `effective=4, transient=1`；`delta=-16 B`（`12,324 B`）-> 安全回退 `effective=0, transient=0`。
- **冷/暖会话（`sessions_r6.csv`）**：
  - `N=8` 全 6 组 `R56 vs R50` 恒定省 `838,192` 拍（`-16.23%` ~ `-20.43%`）；
  - `N=1` mode 2 相比 mode 0：`+38` 拍（冷帧 `+14` 拍），高水位增至 `265,188 / 253,620 B`；
  - `N=8` mode 2 相比 mode 0（`R56`）：GPT `4,326,020 -> 3,275,358`（`-24.29%`）、ViT `4,261,259 -> 3,264,035`（`-23.40%`）；
  - 权重版本切换（`session_ver_R56_c13/14/16/17`）：干净失效重载（`loads=29/30, hits=21/22`）。
- **故障恢复与隔离负例**：
  - `r5_fault_c0..5` 全部通过并恢复运行完整模型（`540,760` 拍）；
  - `mutation_r6.py` PASS（`intentional_negative.json`）：4 类隔离 ledger 变异（`wrong_column`、`stale_x`、`wrong_shift`、`missing_completion`）与 4 类 live VCS 负例（`neg_wrong_col_c8`、`neg_wrong_shift_c16`、`r6_neg_stale_x_c0/c1`）全部按预期拦截。
- **Host C 与 Valgrind**：`sw test`、`test_pack5`（K=64/256 128 cases + C tile order）、`test_rc1_host`（`-std=c11 -O2 -Wall -Wextra -Werror -Wpedantic -Wshadow -Wconversion`）及 4 个二进制的 Valgrind 均 **0 错误、0 泄漏**。
- **模块 / 旧 SFU / 顶层冒烟**：
  - `tb_fusion`：`FUSION_PASS cases=1792`（458,752 元素）；
  - 旧 SFU：`SFU_ACT_MODES_PASS cases=108`；
  - `top_smoke/default`（H1-OFF）：`ai_smoke` 与 `ai_run AI_RANDOM_CASES=20` 均 `TEST PASS`；
  - `top_smoke/h1_on`（H1-ON）：**唯一报错为第 181 行 `CAP2 expected=0x0fff actual=0x1fff`**（其余 1,750+ 项全通过，未改 `tb_ai_accel_smoke.sv`，写入 `COMPATIBILITY.md`）。

---

## 四、静态分析、覆盖率、综合与 5-Corner STA（R6 实测）

### 4.1 SpyGlass `lint/lint_rtl`（0 Fatal / 0 Error / 42 Waived / 0 Overlimit）

| 范围 | 模式 | Fatal/Error | 未豁免 Warning | 详情（相对空基线 `lint_baseline.json=0`） |
|---|---|---:|---:|---|
| Top `ai_accel_top` | `0` (H1-OFF) | `0 / 0` | **5** | `FlopEConst` ×1 (`ai_tensor_sfu_stream.v:579`, `fused_gelu_r` tied low)、`STARC05-2.2.3.3` ×3 (`ai_tensor_sfu_stream.v:591,592,626`)、`W486` ×1 (`ai_dma_burst_planner.v:24`) |
| Top `ai_accel_top` | `1` (H1-ON) | `0 / 0` | **4** | `STARC05-2.2.3.3` ×3、`W486` ×1（无 `FlopEConst`） |
| OOC `ai_tensor_sfu_core` | `0` / `1` | `0 / 0` | 9 / 8 | 含未加载 Top waiver 的 `STARC05-2.11.3.1` ×2、`W287b` ×3 及上述 `STARC05-2.2.3.3` ×3（mode 0 另含 `FlopEConst` ×1） |

> CDC/RDC 说明：本轮及 R5 对 RTL 的 6 文件差异未引入任何新时钟域或复位域，沿用既有单时钟域证据；上述 4–5 条 Warning 未添加任何新 waiver，作为 tapeout lint closure 待办项保留。

### 4.2 VCS RTL 覆盖率（H1-ON 13 用例定向切片，`coverage.csv`）

- 合并总览：`SCORE=50.01`, `LINE=63.23`, `COND=53.24`, `TOGGLE=53.89`, `FSM=15.34`, `BRANCH=52.23`, `GROUP=62.15`。
- 涉及变更的 6 个 RTL 模块：`ai_tensor_sfu_stream`（LINE `96.10%`、BRANCH `84.65%`、COND `76.77%`）、`ai_parallel_compute_dispatcher`（LINE `92.14%`、FSM `80.00%`）、`ai_accel_regs`（LINE `85.52%`）、`ai_accel_opcode_decode`（COND `64.81%`）、`ai_descriptor_validator`（COND `60.29%`）、`ai_tensor_sfu_core`（LINE `20.56%`，因该切片主要走 stream fast-path 未覆盖 legacy FSM）。

### 4.3 全新 OOC DC+PT（`4.0 ns` 与 `2.5 ns`）与 Full-Top 5-Corner PT STA（`ppa.csv`）

| 范围 | 来源 | 周期 | 模式 | 面积 (µm²) | 面积增幅 | Reg / Comb | 工艺角 | Setup WNS / 违例 | Hold WNS / r2r 违例 | Removal 违例 | 状态 |
|---|---|---:|---:|---:|---:|---:|---|---:|---:|---:|---|
| OOC SFU | R6 全新 DC+PT | 4.0 ns | 0 | 97,945.237 | — | 6,843 / 52,396 | SS125 / FFM40 | `0.000` / 0 (slack `0.000 / +1.644`) | `-0.065 (1,236)` / `-0.100 (6,652)` | 0 | PRE_LAYOUT_OOC |
| OOC SFU | R6 全新 DC+PT | 4.0 ns | 1 | 98,143.883 | **`+0.203%`** | 6,876 / 52,723 (`+33` reg) | SS125 / FFM40 | `0.000` / 0 (slack `0.000 / +1.651`) | `-0.065 (1,171)` / `-0.100 (6,689)` | 0 | PRE_LAYOUT_OOC |
| OOC SFU | R6 全新 DC+PT | 2.5 ns | 0 | 99,665.823 | — | 6,843 / 56,433 | SS125 / FFM40 | `0.000` / 0 (slack `0.000 / +0.919`) | `-0.065 (1,312)` / `-0.100 (6,747)` | 0 | PRE_LAYOUT_OOC |
| OOC SFU | R6 全新 DC+PT | 2.5 ns | 1 | 99,909.647 | **`+0.245%`** | 6,876 / 56,595 (`+33` reg) | SS125 / FFM40 | `0.000` / 0 (slack `0.000 / +0.927`) | `-0.062 (1,266)` / `-0.098 (6,725)` | 0 | PRE_LAYOUT_OOC |
| Full-Top | R6 全新 PT（同 RTL R5 DC 网表） | 4.0 ns | 0 | 1,735,801.924 | — | 97,570 / 438,619 | SS125 | `0.000` / 0 | `-0.019` (r2r 1 `-0.009`) | 70,753 | PENDING |
| Full-Top | 同上 | 4.0 ns | 0 | — | — | — | **SSM40** | **`-0.634` / 20,124** | `-0.034` (r2r 0) | 70,753 | PENDING |
| Full-Top | 同上 | 4.0 ns | 0 | — | — | — | TT25 / FFM40 / FF125 | `0.000` / 0 (`+0.703 / +1.189 / +1.148`) | `-0.031(21) / -0.049(1,357) / -0.051(1,366)` | 70,733 / 0 / 0 | PENDING |
| Full-Top | 同上 | 4.0 ns | 1 | 1,736,166.386 | **`+0.0210%`** | 97,603 / 439,296 (`+33` reg) | SS125 | `0.000` / 0 | `-0.019` (r2r 1 `-0.009`) | 70,786 | PENDING |
| Full-Top | 同上 | 4.0 ns | 1 | — | — | — | **SSM40** | **`-0.630` / 19,808** | `-0.034` (r2r 0) | 70,786 | PENDING |
| Full-Top | 同上 | 4.0 ns | 1 | — | — | — | TT25 / FFM40 / FF125 | `0.000` / 0 (`+0.705 / +1.186 / +1.147`) | `-0.031(22) / -0.049(1,304) / -0.052(1,285)` | 70,771 / 0 / 0 | PENDING |

- **重要新发现（R6 5-corner STA）**：28nm HPC+ 低温反转导致 **`SSM40` 在 4.0 ns 下两模式均 setup 违例**（`mode=0`: `-0.634 ns / 20,124 违例`；`mode=1`: `-0.630 ns / 19,808 违例`；因 DC 仅针对 `SS125` 综合，未做 multi-corner 编译）。`mode=1` 未恶化 WNS，但将关键端点从 `tensor_sfu_u/x_r -> norm_product_r` 切换至 `stream_u/phase_r -> sb_p1_r`。`unmapped=0`、`unconstrained_warn=0`、38 个 SRAM 宏均正确映射；pre-layout hold/removal 须在 CTS 与复位同步器约束阶段闭环。

---

## 五、独立空树重建（`PASS` — `independent_rebuild_verify.json`）

- 仅凭 `PIN = b6b5ec8276981c627ea4b1c92346a111a5e0d245` + `$OUT/stage_bundle.zip`（SHA-256 `375e0d2a0e80e639f0107019a56a889ab061b7acb2130099ea69ca1c6aec3fc1`）在 `$OUT/independent_rebuild/run` 执行 `bash bundle/replay.sh /home/ray/nmaforge-v2.0/worktree-v2.2 $OUT/independent_rebuild/run smoke`：
  - `git diff --check` 零告警，`r6_source.sha256` **32/32 OK**；
  - `audit_pair.py --selftest`、`sw test`、`test_pack5`（K=64/256 各 128 例 + C tile order）、`test_rc1_host` 全部 PASS；
  - 3 个 VCS 构建（`hw_no_h1_clean`、`hw_h1_clean`、`hw_h1_probe`）0 error / 0 warning；
  - `smoke` **26/26 PASS**、`main` **16/16 PASS**，默认 `1,083,312 / 1,067,677`、`R3 A0` `738,139 / 724,799`、四格 `683,823/645,519/579,049/540,745`（GPT）与 `675,756/637,452/570,982/532,678`（ViT）与主实验 **0 周期偏差**，clean/probe 0 周期差异，`interaction = 0`。
