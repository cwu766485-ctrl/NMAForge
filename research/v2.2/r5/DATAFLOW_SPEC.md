# R5 研究软件数据流及所有权

R5 只在显式选择器启用，原 RTL ABI 和产品配置继续默认关闭融合。既有 Matrix 0x30 支持 M16 N64 K64/256，K-word=16/64。B 布局等价四个完整 K 的 16 列槽连续排列；C 输出是 16×64 行主序，每行 256 B。旧分 tile GEMM 的四块 C 布局则是 `(c/16)*256 + r*16 + c%16` word，不能直接交给 LN。

R5_W 使用一条宽命令和四段 1024 B 输出读回；另测一段 4096 B。R5_P 在宽 C 的最后一个接受写、命令完成和回收后保留 C，交既有 0x34 Residual 的第二输入。R5_L 保留原 GEMM 和 Host 残差回读，下一 LN 的 16 条命令直接使用残差所在 SPAD 行地址。R5_PL 两边合并。R5_X 采用两个独立 4096 B hidden 对象，初始只装一次，LN 读取当前 X 且 skip 分支继续使用同一对象，C 由投影调用持有，Residual 写另一个 hidden，成功完成后切换。Wo 中间结果无 Host 消费时省回读，Wdown 仍依 layer_outputs 需求每层回读全部 1024 元素。GPT KV 检查、末 LN 和 logits，ViT patch/pos、最终 INT32 LN、CPU pooling、Requant 及分类顺序都保留。

每个 forward 的状态记录 allocator mark、end、device generation、有效位和当前 buffer 索引，视图只在同一有效 generation 和无 pending task 的上下文消费。多行 LN 仍使用原 R4 LN→RQ 事件批量和既有算术；调用者管理长期对象，临时 A/B/C、gamma/beta、LN 输出和 Requant 输出只活跃于其各自 scope。所有地址均由 allocator 分配并受原 guard 检查，32-bit 地址区间计算扩展为 64 bit。Residual 输入与输出不重叠。投影完成后可重用 C，错误则 quarantine，并要求新 generation；没有发布后的静默重试。

R5 全容量只选择验证过的 16×64、完整 K64/256 M3/K256、HW_ONLY 路径，并通过容量预检。对于受限 M3/RollK64、M4 或 AUTO，新增 transient L 路径只在 Residual 之后、下一 LN 完成前保留结果，在所有 Matrix workspace 之前释放，确保不侵占原有 GEMM workspace。其选择须经过三块 4096 B 的 side-effect-free preflight，实际策略打印 requested/effective 及原因。其它不适用条件使用原 R4 策略。

### 代码入口

- `sw/operators/nma_ops_matrix.c`，`nma_r5_wide`，使用既有 layout、weight owner、batch submit/wait。
- `sw/operators/nma_ops_sfu.c`，`nma_r5_begin/end/ln/projection/residual_spad`，扩展原 LN 实现的可选 resident 地址。
- `sw/models/nma_model_tiny_gpt2.c`、`sw/models/nma_model_tiny_vit.c`，保持 CPU reference 源码及数值合同。
- `research/v2.2/r5`，独立 runner、实际交易审计、地址覆盖、消融、故障、重放和打包工具。

R5 不引入 Residual 地址映射 RTL；现有合法宽 GEMM 已经通过数值、地址和系统证据。
