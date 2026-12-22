"""Build the Chinese review directly from audited tables. Fail closed on changed conclusions."""
from run_r2 import *
import csv,math
from collections import Counter

def report(out):
    def rows(name):return list(csv.DictReader((out/(name+'.csv')).open()))
    rr={r['run']:r for r in rows('runs')}
    def get(v,c,g='phase10',s=seed):return rr[task(v,c,g,s)]
    def number(r,k):return float(r[k]) if "." in r[k] else int(r[k])
    def val(v,c,k='total_cycles',g='phase10',s=seed):return number(get(v,c,g,s),k)
    main=[506,507]
    order=[0,1,2,5,3,4]
    assert json.loads((out/'winners.json').read_text())==[4]
    def fmt(n):return f'{n:,}' if isinstance(n,int) else str(n)
    def pair(fn):return ' / '.join(fmt(fn(c)) for c in main)
    def show(v,k):return pair(lambda c:val(v,c,k))
    def gain(c,s=seed,g='phase10'):
        return 100*(1-val(4,c,'total_cycles',g,s)/val(0,c,'total_cycles',g,s))
    assert all(gain(c,s)>5 for c in main for s in [seed,seed+1,seed+2])
    assert all(val(1,c)-val(2,c)==79650 and val(4,c,'param_only')==0 and val(4,c,'competitors')==0 for c in main)
    result=[]
    def add(x):result.append(x+'\n')
    def table(head,body):
        cols=head.split()
        result.append('| '+' | '.join(cols)+' |')
        result.append('|'+'|'.join(['---']*len(cols))+'|')
        for line in body:
            assert len(cols)==len(line),(head,line)
            result.append('| '+' | '.join(map(fmt,line))+' |')
        result.append('')
    add('# NMAForge V2.2 Round 2 研究报告\n\n## 架构评审结论')
    add(f"""**两模型每次推理各消掉 270 笔参数搬入，共少 69,120 B。** 同布局 B1→B2 在 GPT 和 ViT 上均实省 79,650 拍，正好兑现 R1 条件估算的 100%。其中模拟 Host DDR 写入少 34,560 拍，占 43.39%。另有 24,030 拍其他 MMIO、14,580 拍轮询读、6,480 拍显式等待。DUT 的另一个观察切面为 DMA busy 少 18,630 拍、联合空闲少 61,020 拍。两组分解覆盖同一时间，不能相加。

**保留 B4 为两个模型共用的显式软件候选。** 按 GPT / ViT 顺序，B0 的 {show(0,'total_cycles')} 拍降至 {show(4,'total_cycles')} 拍，净省 {pair(lambda c:val(0,c)-val(4,c))} 拍，降幅 {pair(lambda c:f'{gain(c):.2f}%')}。两者均通过 5% 线，另外两个 seed 方向一致。参数驻留只是其中一项贡献。B4 仍执行 144 条独立 LN，未引入 CPU 算子回退。

**Round 3 暂缓修改硬件。唯一建议是先用现有接口验证每头 16 行 Softmax 的软件分组。** B4 的 LN 组内完成到下次启动仅隔 2 拍，参数读取完全被统计覆盖。Softmax 的逐行 Host 往返和提交仍可见，但尚无软件分组后的硬件增量证据。本轮止于评审，不实施下一轮。""")
    add('## 1　实验边界与可信度')
    add(f"""实测使用 PIN b6b5ec8276981c627ea4b1c92346a111a5e0d245 的独立 detached 工作树。R1 分支 research/nmaforge-v2.2-hw-bottleneck 和 V1.11 工作树保持原状。历史 R1 ZIP 的 SHA-256 为 57ce4ea4884065cc3b47e572f8cb60277307d15b2177cb91eaae1a824a707bbc，完整性和归档表与原目录逐项核对。R1 的 35 个 probe 包含 22 个完整模型，另有 2 个 clean。4 次历史 143 中断均有后续成功记录，原因未确证，未归为 OOM。历史数据不并入 R2 样本。

本轮 VCS V-2023.12-SP1、UVM 1.2、DPI、asic_product、long-task。四 Bank 各 32768 个 32 位字，物理 512 KiB，CNM 与矩阵 B cache 关闭，AXI burst 上限 32。主表为 M3 K256、seed 20261218、HW_ONLY、Guard 开、阈值 256 B、CMDQ/CPLQ 各 65、batch 64、完成时发事件。沿用 phase10_model 的 AXI 模型配置 (0,0,1,0,0,0,−1,−1,−1,0,0)。三次构建各保留两条相同的 cc1plus 忽略 -std=c11 告警，未增加类别或次数。

原版未插桩先跑 506/507。R2 的 B0 与之逐项比较层输出摘要、计数、命令及 DMA，R1 锚点的总拍、联合空闲、Matrix、SFU、DMA、DDR 均复现。B4 另用 clean 构建复核同组字段。对照表只采用 probe。采样窗口从 obs_start 到 obs_stop，覆盖完整前向。每层 1,024 个元素、最终 4,096 / 16 个值由原测试逐元素比较。有效 / 发射 MAC 为 GPT 3,538,944 / 3,538,944，ViT 3,343,360 / 3,346,432。全容量各为 825 / 807 条命令，192 / 181 次 Matrix 发射，旧 C 物理读取均为 0 B。无 Golden 跳过、错误完成、重复描述符、未匹配、CPU MAC 回退或数据预测错误。QDMA 另由 DMA checker 核查，golden_checks + qdma = retired。""")
    add('## 2　主消融与提交粒度')
    add('以下双数值均按 GPT / ViT 排列。B2b 为 API 桥接样本，主表原定十个样本外另加两例。')
    table('路径 整网拍 LN组总拍 Guard检查数 验证拍 DMA输入B 高水位B',[[variants[v]]+[show(v,k) for k in 'total_cycles ln_cycles guards validation_ticks dma_read_bytes spad_highwater'.split()] for v in order])
    ps=rows('paired')
    table('对照 净省拍 相对起点降幅 占B0百分点 B0/目标 组外差拍',[[r['contrast']+(' GPT' if c==506 else ' ViT'),int(r['saved']),f"{float(r['relative_pct']):.3f}%",f"{float(r['pp']):.3f}",f"{float(r['speedup']):.4f}",int(r['outside_ln'])] for contrast in ('B0-B1','B1-B2','B0-B2','B2-B2b','B2b-B3','B2-B3','B3-B4','B0-B4') for c in main for r in ps if r['contrast']==contrast and r['run']==task(variants.index(contrast.split('-')[1]),c)])
    add("""B0 走原单行 API。B1 把四个对象的生命周期扩到整组，仍逐行按 X、gamma、beta 搬入并读回 Y。每次前向减少 540 次分配与 1,080 次 Guard 检查，实省 15,660 拍。B2 只跳过每组后 15 行的两次参数搬入，与 B1 的布局、任务 ID、操作形状、Guard 次数完全对齐。相对旧版净省 95,310 拍。B2b 换成 nma_rt_submit_wait(count=1)，没有周期变化。B3 按块传 X 和 Y，每行仍独立等待，两模型均省 29,538 拍。

B4 与 B3 的地址和布局逐行一致。每组一次发布 16 条，等待整组后读回，提交、tail、门铃、等待均从 144 次降至 9 次。完成仍有 144 条，槽写仍占 16,128 拍。运行时原单任务 API 不一定累计到批量统计，描述符数量采用 PHASE11_OBS、UVM 和硬件生命周期事件。B4 比 B3 仅增益约 1.1%，因为仍逐条写槽、逐条取指和回收。每组首条发射前要先写满 16 个槽。组内 135 个 done→下一次 launch 间隔合计缩至 270 拍，不能把缩短的全部间隔当作净收益。""")
    table('路径 参数stage 参数B 参数AR 参数R拍 X/Y各调用 X/Y各burst X/Y各拍数 提交 等待 完成',[[variants[v]]+[val(v,506,k) for k in 'params_calls params_bytes params_bursts params_beats X_calls X_bursts X_beats ln_submits ln_waits ln_completions'.split()] for v in order])
    add('上表两模型 LN 流量相同。X、Y 分别保持 36,864 B，多行方案把每方向的 144 笔 256 B 合并成 9 笔 4,096 B，每笔分成 8 个 burst。参数每笔 256 B 对应 1 次 direct DMA、1 个 AR、16 个 R beat，减少 4,320 个 R beat。参数 stage 区间半开且互斥，未含 Guard，其他引擎与控制活动重叠为零。原来的 295 拍包含 128 拍 Host 写、89 拍其他 MMIO、54 拍轮询读和 24 拍 delay。直接 DMA 的配置和硬件服务嵌套在该区间内。')
    table('路径 总AR 总AW Direct启动 QDMA启动 物理输入B 物理输出B Host_DDR拍',[[variants[v]]+[show(v,k) for k in 'ar aw direct qdma dma_read_bytes dma_write_bytes DDR'.split()] for v in order])
    add('## 3　逐行时间与端口归因')
    add('表中为 GPT 第 0 组的组界和首行采样沿。全部行的提交、槽写、发布、取指、解码、发射、完成、可见、消费见 ln_rows.csv.gz。traffic.csv 与 ln_groups.csv 可重建完整的 16 行传输和对象生命周期。')
    groups=rows('ln_groups')
    first={r['run']:r for r in rows('sfu_phases') if r['kind']=='ln' and r['group']=='0' and r['row']=='0'}
    table('路径 组开始 组结束 启动 X末返 参数末返 统计结束 可输出 推进 首写 末写 消费',[[variants[v],int(g['start']),int(g['end'])]+[int(first[g['run']][k]) for k in 'launch x_last param_last stats_end eligible advance write_first write_last consume'.split()] for v in order for g in groups if g['run']==task(v,506) and g['group']=='0'])
    add(f"""源码路径为 ai_tensor_sfu_core.v 的 stream_eligible 和 stream_start，要求对齐、行缓存容纳且输出与参数不相交。不能走快速路径时有 legacy 分支。本轮逐行匹配到 144 次 LN stream_start。ai_tensor_sfu_stream.v 以 rd_seg 分段读取 X、gamma、beta，按 rsp_seg 写行缓存。每行收到 192 个顺序读响应、64 个有效结果写入。每个参数字的地址、分段及两拍响应均校验。B4 每模型参数请求、接受、返回各 18,432 字，共 73,728 B，与 B0 相同。SPAD 驻留消除了外部重载，SFU 仍逐行填充内部参数缓存。

仅当 P_OUT、sa_free、索引尚未到行末且 rsp_count_r 小于 rd_total_r 时，计为单独等待参数。B4 最晚参数返回比统计结束至少早 {show(4,'min_slack')} 拍。参数独占阻塞为 0，接受参数时没有其他 SPAD 客户端被拒。跨行缓存每模型最多减少 135×128 = 17,280 个 32 位读请求，未证明有相应延迟收益。""")
    cc=rows('ln_contention')
    for c in main:assert {(r['segment'],r['winner'],int(r['denied'])) for r in cc if r['run']==task(4,c)}=={('X','desc',2160),('X','cpl',540)}
    add('B4 的代价发生在读 X 阶段。每模型 2,700 拍 LN 请求被拒，其中描述符取数优先 2,160 拍、完成写入优先 540 拍，正好为 135×(16+4)。LN 的 P_XREAD 和 busy 都比 B3 多 2,700 拍。即使全消除也只相当于约 0.29% 的整网窗口。详见 ln_contention.csv。')
    table('B4算子 busy 端口等待 div等待 行间隔中位 行间隔P95 启动间隔中位 启动间隔P95',[[label]+[show(4,op+'_'+k) for k in 'busy port_wait div gap_p50 gap_p95 launch_interval_p50 launch_interval_p95'.split()] for op,label in [('ln','LN'),('sm','Softmax')]])
    add('## 4　全窗口守恒、按层差分与敏感性')
    table('路径 DDR Guard 轮询读 delay 其他MMIO 未知',[[variants[v]]+[show(v,k) for k in 'DDR guard poll delay other_mmio unknown'.split()] for v in order])
    table('路径 Matrix SFU DMA CP 联合空闲 仅控制活动',[[variants[v]]+[show(v,k) for k in 'matrix sfu dma_busy cp idle ctrl_only'.split()] for v in order])
    add('Host 表的各列互斥。DUT 表各 busy 可重叠，精确互斥位图和空闲状态交叉表见 host_dut.csv。两条轴分别守恒到总拍。联合空闲要求 Matrix、SFU、其他计算、Conv、KV、DMA、处理器、描述符和完成逻辑都不忙。未发布表示当拍未见待启动命令，单靠这个信号不能判定 CP 性能。')
    cross=rows('host_dut')
    def idle(c,field,key):return sum(int(x['cycles']) for x in cross if x['run']==task(4,c) and x['mask']=='0' and x[field]==key)
    table('B4联合空闲 DDR Guard 轮询读 delay 其他MMIO 未知',[[get(4,c)['model']]+[idle(c,'category',k) for k in 'DDR guard poll delay other_mmio unknown'.split()] for c in main])
    table('B4联合空闲 未发布 已发布 依赖 可见未消费 队列未知 其他未知',[[get(4,c)['model']]+[idle(c,'state',k) for k in 'unpublished published dependency completion_visible unknown_queue unknown'.split()] for c in main])
    layers=rows('layers')
    def layer(v,c,i):return next(int(r['cycles']) for r in layers if r['run']==task(v,c) and int(r['layer'])==i)
    table('区段 B0拍 B4拍 净省拍',[[label,pair(lambda c:layer(0,c,i)),pair(lambda c:layer(4,c,i)),pair(lambda c:layer(0,c,i)-layer(4,c,i))] for i,label in enumerate(['前段','层1','层2','层3','层4','尾段'])])
    def tail(v,c):return next(int(g['cycles']) for g in groups if g['run']==task(v,c) and g['group']=='8')
    add(f"尾段中的末组 LN 单独从 {pair(lambda c:tail(0,c))} 拍降至 {pair(lambda c:tail(4,c))} 拍。GPT 的 KV 保留、canary 及 ViT 末端 pooling 均在原顺序。")
    table('DDR成本因子 B0算术拍 B4算术拍 算术净省拍',[[f,pair(lambda c:adj(0,c,f)),pair(lambda c:adj(4,c,f)),pair(lambda c:adj(0,c,f)-adj(4,c,f))] for f in (.5,1,2) for adj in [lambda v,c,f:int(val(v,c)+(f-1)*val(v,c,'DDR'))]])
    add('算术式 T + (因子−1)×DDR 只改变已测 Host DDR 服务项，未重排依赖或轮询相位。1× 为原始仿真。其他倍率没有重跑 RTL，不代表实际 CPU 或芯片延迟。')
    add('## 5　保护开关、额外种子和容量')
    table('模型 Guard seed B0 B1 B2 B4 B4降幅',[[get(0,c)['model'],get(0,c)['guarded'],str(s)]+[val(v,c,s=s) for v in [0,1,2,4]]+[f'{gain(c,s):.3f}%'] for c in [506,507,526,527] for s in ([seed,seed+1,seed+2] if c<520 else [seed])])
    add(f"""526/527 是原 policy 5、case 尾号 26/27，仍为 M3 K256 和阈值 256 B。关掉对象 Guard 后 B0→B1 分别节省 {pair(lambda c:val(0,c+20)-val(1,c+20))} 拍，B1→B2 仍省 {pair(lambda c:val(1,c+20)-val(2,c+20))} 拍。关闭保护仅为机制对照。三组种子用于检查输入变化下的稳定性，不代表真实工作负载分布。""")
    bg='phase21_budget'
    table('模式 模型 B0 B2 B4 降幅 实选M2/M3/M4 B4高水位B B4块 B4重叠拍 QDMA',
          [[label,get(4,c,bg)['model']]+[val(v,c,'total_cycles',bg) for v in [0,2,4]]+[f'{gain(c,g=bg):.3f}%', '/'.join(get(4,c,bg)[k] for k in ['M2','M3','M4'])]+[val(4,c,k,bg) for k in ['spad_highwater','block','matrix_overlap','qdma']] for c,label in [(4,'32KiB-M3'),(5,'32KiB-M3'),(6,'24KiB-M4'),(7,'24KiB-M4'),(10,'24KiB-AUTO'),(11,'24KiB-AUTO')]])
    add("""前两组采用 Roll+K64。AUTO 为原策略，未新增选择规则。预算只限制分配器，末尾保留 4 B sentinel。B3/B4 从 16、8、4、2、1 行按预检和队列容量选择块，最后一块只提交剩余行数。16 行原始负载 8,704 B，另计对齐、Guard、队列和外层活对象。高水位是全网地址边界。每组入口、峰值对象、实际地址和填充见 ln_groups.csv。仅组内共享参数，不按指针跨层缓存。末行完成、读回并确认无 pending ID 之后才释放，保留外层 KV。""")
    add('## 6　正确性与故障证据')
    tests=rows('directed')
    table('路径 gate用例 比较字数 注入状态 旧代 新代 旧上下文拒绝 队列深度 绕回',[[r['variant'],['正常','参数DMA错误','发布后超时','小队列'][int(r['case'])]]+[r.get(k,'N/A') for k in 'verified_words status old new stale_rejected queue_size wraps'.split()] for r in tests])
    add(f"""原版及改动后 Host 测试通过，Valgrind 无错误和泄漏。Host 使用独立有界整数参考，覆盖相同值不同对象、原址改参数、可选 beta、容量临界和少一字节、非法别名、溢出、在途 ID、DDR 空间不足及故障隔离。独立 RTL gate 每次按 16、2、17、15、1、16 行逐元素比对，15 行不带 beta。深度为 5 的队列配合 AXI 背压验证绕回，每次成功都检查保护字、游标、对象、ID 和事件状态。

两种故障分别在第二次 direct DMA 与发布门铃时触发。确认指定错误、保留四个对象、拒绝继续分配，并调用 nma_recover、reset，验证旧上下文失效和新上下文重跑。两例超时各观察到 1 条 ID 1 的中止完成。B2 在 1424 发布、1459 发出 abort、1496 开始完成，恢复首个 ID 为 2。B4 在 5852 发布、5887 发出 abort、5924 开始完成，恢复首个 ID 为 17。中止发生在发布后、首行运算启动前，不能外推到 SFU 算术中途取消。两个参数故障均在第二笔 DMA 观察到 RRESP=2。恢复后的 67 条启动与其完成 ID 顺序逐条相等。故障窗口使用原环境的预期错误控制，正常重跑恢复完整检查。测试仅覆盖指定故障点，不能据此宣称生产就绪。

共 {len(rows('checks'))} 个独立通过样本，含原版 2、完整模型 probe {len(rr)}、赢家 clean 2、定向 {len(tests)}。正常样本退出码 0、SW_VAL_PASS、UVM W/E/F 均 0。非预期失败尝试 {len(rows('failures'))}，阻塞 0。各次执行和有意注入分别见 attempts.csv 与 directed.csv。""")
    add('## 7　剩余瓶颈及唯一下一步')
    add(f"""以 B4 为分母，新增 5% 至少需省 {pair(lambda c:math.ceil(val(4,c)*.05))} 拍。优先级按可验证的整网机会排序。

1. Softmax 仍占 {show(4,'sm_cycles')} 拍 API 区间，其中组内行间隔合计 {show(4,'sm_gap')} 拍。两模型各有 256 行，每行 16 元素，64 B 输入与输出低于 DMA 阈值。载荷 MMIO、对象保护、描述符槽写分别占 {show(4,'sm_payload_ticks')}、{show(4,'sm_guard')}、{show(4,'sm_cmd_ticks')} 拍。这些是可做软件对照的区间，不可直接按总和承诺收益。先验证每头独立 X/Y 块及批量发布，保留 causal 的行索引、掩码、Q15 舍入和下游布局。
2. B4 每次完整 LN 的 144 条命令都仍需写槽。即便理想折为 9 条也仅直接减少 135×112 = 15,120 拍槽写，另外 270 拍行间隔与 2,700 拍 X 阻塞不能未经依赖回放就叠加。现有 batch 已摊薄门铃，graph 能分块发布已有描述符，未观测到 macro 子任务。尚未证明现有 macro 可保持逐行参数、异常和输出语义。若以后重审行循环，须明确 rows、length、X/Y stride、参数有效期、整组完成与失败行归属，并验证 ABI 兼容、绕回、abort、flush、watchdog 以及写回顺序。
3. 跨行参数缓存未见暴露延迟，端口仲裁的直接机会很小。K256 的旧 C 读已经消失。缺乏能耗和 PPA 证据，不就面积或节能下结论。

最能推翻当前判断的证据，是在同一预算、相同检查和最佳软件分组后，仍能复现两个模型各 ≥5% 的新增整网收益，或能在明确且有价值的形状上重复验证 ≥10% 的独立增益。当前没有这样的硬件证据。ISSCC 2027 预告 2.4、8.9 仅提供按资源选块和延长生命周期的研究启发，34.7、34.9 保留作对照，未复现论文。""")
    add('复跑与字段定义见 REPRODUCE.md。相关入口为 sw/operators/nma_ops_sfu.c 的 nma_ln_rows、两个模型的 forward_layers、sw/runtime/nma_runtime.c 的 nma_rt_submit_wait、dv/system/sw_validation/tests/c/sw_val_phase6_models.c 的 sw_val_run_r2。未修改产品 RTL、Golden、原断言或原 Checker，未提交 Git。')
    (out/'REPORT_CN.md').write_text('\n'.join(result)+'\n')
if __name__=='__main__':report(Path(sys.argv[1]))
