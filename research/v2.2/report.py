"""Render the Chinese review memo directly from the audited ledgers."""
from pathlib import Path
import os,sys,shutil
from compare import load,partition,dut_partition
from analyze import rows
from run_r1 import kit
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.ticker import FuncFormatter

def table(header,items):
    def fmt(x):
        return f'{x:,}' if type(x)==int else str(x)
    def line(values):
        assert len(values)==len(header),(header,values)
        return '| '+' | '.join(map(fmt,values))+' |'
    return '\n'.join([line(header),line(['---']*len(header))]+[line(x) for x in items])

def figure(out,data,host):
    if host:
        parts=['ddr_in','ddr_out','direct_setup','direct_poll','cmd_slot','publish','completion_wait','payload','guard','kv_canary','event','other']
        labels=['DDR input','DDR output','DMA setup','DMA poll','Slot writes','Publish','Completion wait','SPAD payload','Guard','KV canary','Events','Other']
    else:
        parts=['idle','control','DMA','Matrix+DMA','Matrix','SFU','KV','other']
        labels=['Idle','Control only','DMA only','Matrix + DMA','Matrix only','SFU','KV','Other']
    colors=['#cdd8e3','#70849b','#187f83','#efb64c','#375a97','#ad4b50','#845b9a','#6fb7a1','#ac8363','#39465f','#b4581f','#54565a']
    names=[(i,f'{"GPT" if i%2==0 else "ViT"}  /  M{(i%10)//2}  {"K256" if i>=500 else "Roll+K64"}') for i in [506,508,406,408,507,509,407,409] if f'phase10_case{i}' in data]
    fig,ax=plt.subplots(figsize=(12,5.8))
    for y,(idx,title) in enumerate(names):
        x=0
        d=data[f'phase10_case{idx}']
        bins=partition(d) if host else dut_partition(d)
        for j,k in enumerate(parts):
            width=bins[k]
            ax.barh(y,width,left=x,height=.62,color=colors[j],label=labels[j] if not y else None)
            x+=width
        assert x==d['cases'][0]['total_cycles']
        ax.text(x+14000,y,f'{x:,}',va='center',fontsize=9)
    ax.set_yticks(range(len(names)),[n for i,n in names])
    ax.invert_yaxis()
    ax.set_xlim(0,1290000)
    ax.xaxis.set_major_formatter(FuncFormatter(lambda v,_:f'{v/1e6:.1f}M'))
    ax.set_axisbelow(True)
    ax.grid(axis='x',alpha=.23)
    ax.tick_params(length=0,pad=8)
    for s in ax.spines.values(): s.set_visible(False)
    ax.set_title(('Host service' if host else 'DUT activity')+'   /   mutually exclusive cycles',loc='left',fontsize=16,pad=20,weight='bold')
    ax.legend(loc='upper center',bbox_to_anchor=(.5,-.12),frameon=False,ncol=6 if host else 4,fontsize=9)
    fig.subplots_adjust(left=.20,right=.98,top=.86,bottom=.24)
    fig.savefig(out/('host.png' if host else 'dut.png'),dpi=150)
    plt.close(fig)

def render(out,data):
    def row(i,gate='phase10'):
        return data[gate+'_case'+str(i)]
    def c(i,gate='phase10'): return row(i,gate)['cases'][0]
    def api(i,tag): return next(d for d in row(i)['api_stats'] if tag in d['api'])
    def base(i): return 'GPT' if i%2==0 else 'ViT'
    def side(keys,ids=(506,507)):
        return table(['指标']+[str(i) for i in ids],[[label]+[c(i)[k] for i in ids] for label,k in keys])
    def val(z): return int(z) if z.lstrip('-').isdigit() else z
    def report_table(filename,fields,pred=lambda r:True,header=None):
        return table(header or fields,[[val(r[k]) for k in fields] for r in rows(out/(filename+'.csv')) if pred(r)])
    def ksum(i,k): return sum(x.get(k,0) for x in row(i)['matrix_fsm'])
    def paired(test):
        return [r for r in rows(out/'paired_deltas.csv') if r['comparison']==test]
    def deltas(name,keys):
        return table(['基线→目标']+keys,[[r['base'].split('case')[1]+'→'+r['target'].split('case')[1]]+[int(r[k]) for k in keys] for r in paired(name)])
    def sens(i,target,pct):
        return next(d for d in row(i)['sensitivity'] if d['target']==target and d['pct']==pct)
    def sweep(tag):
        cells=[tag]
        for i in [506,507]:
            for pct in (25,50,100):
                x=sens(i,tag,pct)
                cells.append(f"{x['cut_model']:,} / {x['reduction']:.2%} / {x['speedup']:.3f}×")
        return cells
    def op_rows():
        return [[base(i),r['api'],r['n'],r['total'],r['busy_sfu'],r['busy_dma'],r['idle'],r['p50'],r['p95'],r['max']] for i in [506,507] for r in row(i)['api_stats'] if 'layernorm' in r['api'] or 'softmax' in r['api']]
    def budgets():
        return [[i,base(i)]+[c(i,'phase21_budget')[k] for k in 'budget spad_highwater M3 M4 total_cycles qdma matrix_overlap all_idle sfu'.split()] for i in [4,5,6,7,10,11]]
    def scans():
        return [x for i in [0,2,4] for x in row(i,'phase10_scan')['scan']]
    def threshold(n):
        items=[x for x in scans() if x['bytes']==n]
        return [n]+[str(x['cycles'])+(' DMA' if x['dma_read'] else ' MMIO') for x in items]
    def batch(i):
        r=row(i,'phase10_scan')['scan'][0]
        return [r['batch'],r['batches'],r['cycles'],round(r['cycles_per_task'],2),r['mmio_reads'],r['mmio_writes'],r['slot_writes']]
    def shape(i,k):
        return next(x for x in row(i,'phase21_gemm')['boundary'] if x['K']==k)
    def bound(k):
        r=shape(2,k)
        return [k,r['step'],r['parts'],r['k_words'][-1]*4,r['useful'],r['old_c_B'],r['descriptors'],r['mixed_desc']]+[shape(i,k)['cycles'] for i in range(4)]
    def baseline(i):
        return [base(i),i]+[c(i)[k] for k in 'total_cycles descriptors matrix_launches matrix_busy matrix_mac_cycles sfu dma_busy all_idle'.split()]
    def host_row(i):
        p=partition(row(i))
        return [base(i),p['ddr_in']+p['ddr_out'],p['cmd_slot']+p['publish']+p['completion_wait'],p['direct_setup']+p['direct_poll'],p['payload'],p['guard']+p['kv_canary']]
    def winners(who):
        return report_table('winner_loser',['run','winner','loser','mask','cycles'],lambda r:r['run'] in ['phase10_case408','phase10_case409'] and r['loser'] in who)
    partial=next(d for d in scans() if d['bytes']==65 and d['threshold']==64)
    doc=f"""# NMAForge V2.2 R1 ｜ 数据流与存储系统架构评审

**决策：SW FIRST，产品 RTL HOLD。唯一建议是先在现有 ABI 上验证每 16 行驻留一份 LayerNorm gamma/beta。** 两模型都测到 270 次可重复输入，合计 69,120 B、79,650 拍阻塞区间。理想上界分别为 {79650/c(506)['total_cycles']:.2%}、{79650/c(507)['total_cycles']:.2%}，须净省至少 54,166 / 53,384 拍才过线。本轮没有实现驻留，也没有一个硬件方案取得双模型 ≥5% 的实测证据。

**本轮 RTL · 全容量强基线**　两模型全容量最快已测均为 M3 K256。下表及全文周期单位均为 aclk 拍。数据见 cases.csv 的 506、507。测试范围不包含 Roll+K256。

{table(['模型','case','总周期','描述符','Matrix 数','Matrix busy','MAC 活跃','SFU busy','DMA busy','联合空闲'],[baseline(i) for i in [506,507]])}

**前三项时间去向**　以互斥的 Host 服务类别排序，第一是命令提交及完成等待，第二是模拟 DDR 搬运，第三是直接 DMA 配置与轮询。等待包含有用的引擎工作，不能当作可消除开销。优先可做软件对照的具体对象是行级 SFU 的重复搬运。

{table(['模型','模拟 DDR','命令与完成','直接 DMA','窗口数据','guard 与 KV 哨兵'],[host_row(i) for i in (506,507)])}

**最大反证**　更多并行未必更快。Roll+K64 M4 的 GPT / ViT 分别重叠 18,736 / 17,434 拍，却比 M3 多 12,428 / 11,411 拍。K256 的两例 M3 旧 C 均为 0，Matrix busy 本身不足 5%。继续扩大 K、先改仲裁或缩窄 PE 都缺乏整网依据。

![由 Host 叶子调用划分的独占周期](host.png)

![按引擎组合与控制划分的独占周期](dut.png)

图中两种视角各覆盖完整窗口，不能跨图相加。控制器与引擎重叠时第二图保留引擎组合，原始位图见 cycle_partition.csv，交叉证据见 host_dut_overlap.csv、overlap.csv。图中总数均为实测，无按算力外推。

## 1　窗口、复核与主瓶颈

**源码已确认**　基线 b6b5ec8276981c627ea4b1c92346a111a5e0d245，历史产品点 797b0efa6f57afaf4895e69c1cd990b69d0c669e 的 rtl tree 同为 8c6d22c7e81cbea9491e5a54847687a9aacd4bc4。只在 OUT 生成零时间 C 作用域标记和上升沿 TB 观察器。VCS V-2023.12-SP1、UVM 1.2、asic_product、long-task、双并发、seed 20261218。物理容量 4×32768×4 B，CNM 和 GEMM B cache 关，DMA burst 上限 32。展开 config 依次为阵列边长 16、读 FIFO 8、A-cache 开、Next-K 开、B-cache 关、弹性转发、融合双缓冲回写、输出重叠、直接预取、操作数级均开。配置允许不代表已触发。ISSCC 预告 2.4、8.9、34.7、34.9 只作为提问来源。

**历史 RTL 与本轮 RTL**　28 条模型、22 条预算和 4 份边界原始日志在 history_logs.csv 独立复核。两次构建，各有两条相同的 C++ 忽略 -std=c11 告警。clean 506/408 和 probe 原始计数无漂移。35 probe 加 2 clean，全部退出 0、SW_VAL_PASS、UVM W/E/F 0/0/0。全模型 16+6，各层 1024 元素，最终 4096/16 输出与参考一致。全容量每例对照 72 字段，预算按可比项对照。Golden skip、CPU MAC、错误完成、未匹配完成、DMA 数据与地址错误、guard 失败均为 0。GPT useful=issued=3,538,944，ViT 3,343,360→3,346,432，差 3,072 为 padding。QDMA 经 DMA checker，golden_checks+qdma=retired。详见 checks.csv、model_audit.csv、minimal。

{side([('HAL 读次数','mmio_reads'),('HAL 写次数','mmio_writes'),('读写实测拍','mmio'),('轮询请求拍','poll_delay_cycles'),('轮询实测拍','actual_delay'),('模拟 DDR 拍','ddr_host_ticks'),('wait 栈拍','cpu_wait_cycles'),('控制独占拍','ctrl_only'),('已发布但引擎空闲','published_engine_idle'),('依赖等待','dep_wait'),('CPL 满','full'),('窗口内 SPAD Host 冲突','host_conflict')])}

**本轮 RTL**　phase10_model 从 obs_start 到 obs_stop。前段/四层/尾段分别为 GPT {', '.join(str(r['cycles']) for r in row(506)['cycle_partition'] if r['view']=='layer')}，ViT {', '.join(str(r['cycles']) for r in row(507)['cycle_partition'] if r['view']=='layer')}。GPT 窗口 [349,1083661)，HAL 读 448,146、写 231,707、delay 109,827、DDR 输入 248,320 和输出 45,312，合计 1,083,312。显式延时 36,609 次，每次请求 4 个上升沿，入口至出口相距 3 拍，见 ai_sys_ctrl_if.sv 的 wait_cycles。UVM AXI-Lite 还计窗外初始化和收尾。guard 计 allocator，GPT 的额外 2 写 8 读是 KV canary。Host 服务未知 0，不代表 DUT 空闲均可归因。未发布与在途必须结合 busy、队头、CPL 识别，见 idle_causes.csv。

**模型边界**　nma_hal_dpi.c 每字 32 bit 的 DDR 任务，GPT 为 2×496640/4+181248/4=293632 拍，ViT 为 2×490752/4+172288/4=288448 拍。它反映仿真 Host 服务，不能折算实际 A53 或 DDR 总线时延。参考计算、打包和部分 CPU 非 MAC 操作不推进仿真时间。

## 2　行级 SFU 与中间数据复用

**本轮 RTL**　api_stats.csv 为入口到返回，op_breakdown.csv 为引擎 busy。两模型各有 400 条行级任务。指令号用十进制，48 GEMM，50 Softmax，52 Residual，53 GELU，54 Requant，56 LN，57 causal Softmax，67/68 KV，96 QDMA。

{table(['模型','入口','行数','总拍','SFU','DMA','联合空闲','p50','p95','max'],op_rows())}

{report_table('op_breakdown',['run','op','n','total','launch_done','read_B','write_B'],lambda r:r['run'] in ['phase10_case506','phase10_case507'])}

**本轮 RTL · GPT 首个 head**　api.csv 23–41。QK [62124,63798)，16 次 causal Softmax [63798,74118)，Requant [74118,75837)，AV 含后处理 [75837,77730)。每行 scores 与 probs 各 16 个 int32，按 64 B 窗口往返。256 行每方向 16,384 B。GPT 两方向各余 256 B 来自 4 次 KV 写、读，ViT 输入无余量，输出余 64 B 来自末端 Requant。见 stages.csv 和 sw/models/nma_model_tiny_gpt2.c:330–382。当前 CPU 提取 Q/V、转置 K，scores 和 probs 通过 Host 数组衔接，Requant 把整头 Q15 转 INT8，随后按 A 布局重打包，AV 输出由 CPU scatter。中间数组无需 CPU 数值计算，但现有 ABI 要求主机可见，消除往返必须保留 mask、布局和 KV 校验。

**本轮 RTL · GPT 首组 LN**　组 0 [377,28937)，首行 [377,2162)。X、gamma、beta 分别在 [433,728)、[728,1023)、[1023,1318) 送入 SPAD 9600、9872、10144。1318 提交，1436 写完，1441 发布，1460 门铃，1461 fetch，1511 decode，1514 issue，1515 launch，1516–1813 访存，1815 done，1823 retire，1824 CPL 可见，1869 消费，Y 从 10416 读回。见 descriptor_timeline 第 0 条、ln_inputs、ln_groups。每行 3 入 1 出各 256 B、1 提交 5 次等待。9 组各 16 行，组内参数指针恒定且权重只读，按组界重置版本。每组重复 30 笔，每笔 295 拍。可驻留净参数 512 B，另需对齐和 guard，可沿用本行两块参数区并延长生命周期，须验证 allocator 峰值。即使驻留，SFU 仍须逐行读参数。

**本轮 RTL**　sfu_phases.csv 中 GPT LN 的 XREAD、均值、方差、均方、开方、倒数、OUT、FINISH 依次 9504、1439、9216、2534、5040、4896、9936、144 拍。causal 的 XREAD/SUM/RECIP/OUT/FINISH 为 4608/4096/15360/5376/256。draining 独立位与状态可重叠。两者 SPAD 被拒均为零，outstanding 且无响应不等同饥饿。逐行空闲远大于单独算术可缩区间。仅加速 LN 或 Softmax 算术，理想上限不足 5%。
"""
    doc+=f"""
## 3　命令、同步与后处理

**本轮 RTL**　506/507 各 825/807 条，扣除 Matrix 192/181 后为 633/626。M4 还须扣除 QDMA。每条槽写 16 字，GPT 共 13,200 次，约占 33,101 次写的 39.88%，实测 92,400 拍。CPU wait 覆盖设备工作。不能把 wait 再加到 Host 柱图。nma_driver.c:667 写槽，submit_batch 更新 tail 并按条件 kick，nma_poll 查队列并消费四个完成字。nma_runtime.c:155–167 等待整批、核对 ID。模型实际使用单任务或分组提交，未观察到 macro 子任务或乱序退休。

{side([('描述符','descriptors'),('提交批次','submit_batches'),('实际最大批','submit_max'),('门铃次数','doorbells'),('直接 DMA 笔','direct'),('QDMA 笔','qdma'),('QDMA 字节','qdma_B'),('队头依赖拍','dep_wait'),('CPL 满拍','full')],(506,507,408,409,508,509))}

**本轮 RTL · VDOT**　phase10_scan 每例核对 128 条描述符、128 次完成和 64 个最终值 8。批量能摊薄命令头尾、门铃与等待，槽写保持 2048 次。没有证据把该斜率用于多行 Softmax。

{table(['批上限','提交批数','总拍','拍/任务','读次数','写次数','槽写'],[batch(i) for i in range(6,12)])}

**本轮 RTL · Matrix→SFU**　两个强基线各有 32 个 int8_gemm_post 上层调用，128 次内嵌 Requant 和 64 次 GELU 共 74,304 拍。与独立的 25 次 Requant 分开，详见 api_stats、op_breakdown、tiles。GPT op 18 的首片 seq17 在 38372 完成，38429 消费，C=14752 交给 seq18，sp_q=18864，39014–39245 读回后才可复用。已有 C 驻留消除了部分外搬，未消除中间 SPAD 读写。按两模型各 128 个 256 元素 INT32 结果及 64 次原位 GELU，直连理论上最多绕过 (128+64)×2×1024=393,216 B 内部往返，须保留最终输出和分片累加。该数不能再当 DMA 节省。GELU 后再 Requant 的舍入、饱和、背压与异常排空都要保持。

## 4　两槽重叠为何变慢

**本轮 RTL · 同 K 同槽策略配对**　paired_gemm.csv 对每次逻辑 GEMM 按模型、层、API、序号匹配，非 GEMM 耗时逐项相等。下两表均为后者减前者。第一表含交叠计数，第二表各服务互斥可直接求和，未列出的 Host 项差为零。

{deltas('M4_minus_M3','total_cycles qdma direct matrix_overlap busy_overlap_mac matrix_busy dma_busy denied_matrix denied_dma'.split())}

{deltas('M4_minus_M3','host_cmd_slot host_publish host_completion_wait host_direct_setup host_direct_poll host_event total_cycles'.split())}

M4 把每个逻辑 GEMM 的一笔直接 B 搬运改为按输出 tile 的 QDMA，GPT/ViT 少 57/58 笔直接 DMA，多 192/181 条 QDMA。B 字节总量保持不变。分组减少发布和直接 DMA 轮询，但槽写、事件读及完成等待增加更多。重叠中包含访存、排空和争用，不能按每重叠拍省一拍结算。见 dma_sizes、batches、host_calls、paired_deltas。

**本轮 RTL · 408 首组事件**　sw_val_phase6_models.c:160 配置，在 CMD_CTRL 写 2，dispatcher:642 锁存，:311 选择完成信号。seq17 在 36578 launch，36580 DMA 开始，36811 DMA done，36812 QDMA done，36813 event 1 可见且首片 issue，36814 清除并 launch。seq19 在 36868 启动，36870 搬另一 B 槽，第一 Matrix 到 37088，第二个 QDMA 到 37116，37117 event 2 就绪，37118 第二 Matrix launch。两槽 B=10640/11664。第一条 QDMA 到 37382 才被 Host 消费。37529 整组 Matrix 消费完，再顺序后处理，38351/39165分别释放输出，下一组提交 40195。以 events、tiles 和 descriptor_timeline 为准。核对早期信号与消费顺序不等于支持任意跨任务乱序。

**本轮 RTL · Matrix 被拒**

{winners(['banked','line'])}

**本轮 RTL · DMA 被拒**

{winners(['dma','dma_line'])}

408 旧 spad_contention=5560，但 Matrix 被拒 6512 拍，DMA 被拒 3400 拍。前者还包括控制端口优先，后两者均非净损失。408 在 36815 由 DESC 胜过 banked 和 CPL，36816 由 CPL 胜过 banked，首段详见 contention.csv。ai_spad_arbiter.v:79–140、190–201 的 DESC/CPL 优先与数据轮转逐次检查，响应按标签配对两拍。ai_scratchpad.v:107 的 line 即便局部写也使能四 bank，banked 同样占四 bank。本组 Matrix/DMA 争用未观察到不同 bank 可双发机会。上游未送入仲裁器的潜在请求无法独立计数。无请求不等于被拒。

## 5　传输与预算

**本轮 RTL**　AXI 以 ID 和顺序核对首末 beat、LAST、B、WSTRB，单 burst 不跨 4 KiB，拆分次数由 DMA predictor 给出。SPAD 内部取描述符，未混入 AXI 数据读。AR 到首 R 会含前序在途请求阻挡，累加值不能充当关键路径。见 axi_latency、burst_distribution、axi_stalls 和 axi_transactions。506 有 1,218 次 AR，首 R p50/p95/max=99/261/289 拍，498 次 AW 的 WLAST→B 各 1 拍。低 dma_stall 无法排除启动和读等待。

{side([('DMA 读 B','dma_read_bytes'),('DMA 写 B','dma_write_bytes'),('4 KiB 拆分次数','splits_4k'),('直接 DMA 忙拍','direct_busy'),('QDMA 忙拍','qdma_busy'),('DMA stall','dma_stall')],(506,507,508,509))}

**本轮 RTL · 相同有效载荷往返**　threshold 扫描只测 stage 和 read 两个调用，原例均逐字节比较。

{table(['有效 B','阈值 64','阈值 256','阈值 1024'],[threshold(n) for n in [64,65,128,256,512,1024,4096]])}

65 B 在阈值 64 下指令取整至 {partial['dma_words_B']} B，Host 输入缓冲清零并扩至 80 B，读总线 {partial['ar_bus_B']} B，写总线 {partial['aw_bus_B']} B、有效 {partial['aw_valid_B']} B，最终只复制 65 B。MMIO 路径写末字时将余下三字节补零，读取时只复制有效字节。依据 nma_runtime.c:122–143、182–224 和 scan.csv。不能将固定地址、无模型依赖的微测交叉点直接写成全网最优阈值。

**本轮 RTL · 软件预算**　含 4 B sentinel，物理 SRAM 未变化。

{table(['case','模型','预算 B','峰值 B','实选 M3','实选 M4','总拍','QDMA','重叠','空闲','SFU'],budgets())}

{deltas('24KiB_AUTO_minus_M4','total_cycles descriptors qdma matrix_overlap denied_matrix all_idle'.split())}

AUTO 只在放不下 M3 时退到 M4。两个模型均未选 M2。24 KiB 对固定 M4 的差值不足 1%，主要阻塞仍是 Host 与逐行服务。32 KiB M3 是低占用参照，不能跨预算声称硬件收益。

## 6　K 切分、缓存、部分和及位宽

**本轮 RTL**　配对控制槽策略，先 Exact→K64→K256，再独立比较 K64→Roll+K64。高水位单位 B。

{deltas('Exact_to_K64','total_cycles descriptors matrix_busy old_c_B c_write_B mat_pf_wait'.split())}

{deltas('K64_to_K256','total_cycles descriptors matrix_busy old_c_B c_write_B mat_pf_wait'.split())}

{deltas('K64_to_RollK64','total_cycles spad_highwater descriptors old_c_B'.split())}

GPT / ViT 的旧 C 为 Exact 688,128 / 652,032 B，K64 各 49,152 B，K256 均为 0。实际 acc_read_issue 接纳、FIFO response_acc、写掩码逐笔核对。每条 16 B 旧 C 有 2 拍 phase=1，随后 phase=2 等写接纳。Exact GPT 43,008 次对应 86,016 拍 phase=1。不能把全部 busy 差归给旧 C。具体见 matrix_fsm、matrix_summary 和 memory_traffic。

{table(['case','busy','MAC','drain','ST_WRITE','ST_DONE','预取完成','预取覆盖拍','暴露等待','FIFO 峰值','容量合格','A 命中','重复 A 读 B'],[[i,c(i)['matrix_busy'],c(i)['matrix_mac_cycles']]+[ksum(i,k) for k in ['drain','st9','st11','pf_completed','pf_overlap','pf_wait']]+[max(r['highwater'] for r in row(i)['matrix_fsm']),ksum(i,'eligible'),ksum(i,'cache_hits'),c(i)['repeat_a_B']] for i in (106,107,206,207,506,507,508,509)])}

**源码已确认 + 本轮 RTL**　ai_tensor_matrix_core.v:92、501–509、2217–2218，tile_desc 的 K-word=tk/4。16 个 K-word 只容纳 K≤64。每次 main_idle_start 清有效位，每条任务至多一个 16×16 输出 tile，命令内横向复用机会 0，命中率 N/A，initial/prefetch copy 合计为 0，转发未形成命中。跨命令重复 A 只在同版本 packed A 内计算，已排除 DMA/描述符覆盖，不能当硬件命中。ST_DONE 还可能排空重叠写回。Next-K 可覆盖部分装载，剩余等待见 ST_PREFETCH_WAIT，未单独采集每次预取失败原因。K256 M3 即使消掉整个 Matrix busy 也不到 5%。

**本轮 RTL · 定向 M20 N48**　原队列 5、批最多 4，带背压。每形状 960 个独立 dot 校验和另一次 GELU+Requant 逐元素校验。下表 step/尾片/描述符/旧 C 以 K256 M3 为例，四个周期列只含 dot。useful=issued。所有分片 K-word 见 boundary.csv。

{table(['K','step','片','尾 K','MAC','旧 C B','描述符','混合估算','K64 M3','K64 M4','K256 M3','K256 M4'],[bound(k) for k in [60,64,68,252,256,260]])}

**推导或模型**　plan_gemm 对不能整除的步长连续折半，最小 16。256→260 工作量仅增 1.5625%，却由 1 片变为 16×16+4 共 17 片。M3 描述符 6→102，旧 C 增 61,440 B。AXI 反压并集 {shape(2,256)['axi_stalls']}→{shape(2,260)['axi_stalls']} 拍，不能解释全部差异。若 256+4 保持原次序，两个 tk 都是 4 的倍数，理论 M3 可为 12 条、M4 另加 6 条 QDMA，仍须解决槽步幅、紧凑布局与末片对齐。未运行该策略。

**源码已确认 · PE**　ai_tensor_matrix_array.sv:37、55、86，累加 40 位，64 位为符号扩展导出。仅零初值无 bias 的有符号 INT8 最坏正积 16384，K=16/64/256 的安全位宽为 20/22/24 位。全合法长度、GEMV、偏置、累加及后处理尚未覆盖，无窄化、功耗或 PPA 结论。
"""
    doc+=f"""
## 7　敏感性与评审决定

**推导或模型 · 独立单因素**　每格依次为局部可缩拍数 / 周期下降 / 同频加速比。T′=T−Δ，下降为 1−T′/T，加速为 T/T′。100% 是理想边界。各行交叠，尤其 MMIO 含命令槽、hw_post 含 hw_gemm_post，严禁叠加。

{table(['目标','GPT 25%','GPT 50%','GPT 极限','ViT 25%','ViT 50%','ViT 极限'],[sweep(tag) for tag in ['host_mmio','host_ddr','host_cmd_slot','host_payload','reuse_ln','hw_direct_dma','hw_post','hw_gemm_post','hw_ln','hw_softmax','hw_residual']])}

**回放范围**　intervals.py 以 Host 叶子顺序、批提交、槽写、发布、fetch、issue、启动、引擎互斥、完成及可见性为约束，加入 DMA 顺序、事件依赖、C 分片、两槽和 sp_q 复用边。所有节点按相对间隔重建，原样回放总长及节点最大误差均为 0，见 replay.csv。原样重建只验证记账一致性，不能证明反事实准确。Host 单因素仅压缩未发布且 DUT 全闲的目标区间，端点按已消耗比例移动，所有后继相对平移。LN 参数复用只去掉整段独占搬运及其自身轮询，保留原 SFU、其他任务、guard 和调用次数。每组首行保留，连在一起的两笔合算一个区间，共 135 段。其总上界中 34,560 拍是模拟 DDR 输入，若这部分完全免费，其余至多 45,090 拍，排名和门槛依赖平台。

**硬件局部界**　保持 Host 单次成本不变，只对孤立命令按可变 busy 的比例缩短，在实测轮询间隔内仅移除完整空转轮次，SFU 每轮 15 拍，直接 DMA 每轮 9 拍，保留最终成功检查与固定开销。冻结其他并行簇、资源顺序和仲裁，不预测总线乱序或改变发射后产生的新冲突。DMA 砍半的局部模型可过 5%，但含外部响应、首拍等待等不可直接由 RTL 消除的时间，没有可实现的减半证据。Host 服务更便宜时硬件权重上升，不能向板上承诺。批量、阈值和 K 差分验证的是各自原程序，不能代替目标原型。

| 方向 | 结论 | 最小后续对照与风险 |
|---|---|---|
| 行级 SFU | SW FIRST | 先复用参数，再考虑多行计数与地址步进。留意参数版本、行掩码和取消。 |
| 命令与同步 | HOLD | 利用现有批量、事件和预打包对照。模板可减少槽写但需一致性与回绕验证。 |
| Matrix–SFU | HOLD | 先保持 C 驻留并批提交。直连需 FIFO、反压、旁路、异常恢复和严格量化顺序。 |
| SPAD 与 DMA | HOLD | 先调整发射与搬运粒度。四 bank 重叠使单纯重映射受限，双接纳增加掩码比较、旁路和时序压力。 |
| A-cache、Next-K、旧 C | 全网 NO-GO，K260 专项 | 先评估混合尾片。跨命令缓存需要版本、失效和一致性成本。 |
| PE 40 位 | HOLD | 仅保留 PPA 研究问题，缺完整数值域证明和物理证据。 |

### 唯一建议的下一轮主实验，尚未启动

用相同 M3 K256、相同 seed 和 guard，做逐行原实现与每组只 stage 一次 gamma/beta 的单因素对照。沿用现有描述符及完成协议，X/Y 和每行算术不变。先固定 16 行一组，在组开始取得参数区、逐行复用地址、末次完成后释放。要求每网参数输入从 288 笔降至 18 笔，DMA 读少 69,120 B，描述符数不变，SPAD 参数读量不变，全部层与输出位精确，报告新增峰值和两模型净周期。门槛分别为 54,166/53,384 拍。失败时分离生命周期、对齐、额外提交及 Host 模型影响。若软件已消除主要开销，不据此新增 RTL。若仍有硬件残差，再评估最小行循环控制与参数地址保持寄存器，检查 RAW/WAR/WAW、复位与 abort、队列回绕、错误响应、部分提交、饱和舍入与 causal 位精确性。

### 失败、限制与可审计范围

- 37 个有效用例失败 0，阻塞 0。开发过程中分析器曾错误地把请求延时等同于经过拍数、把区间内节点按整段移动、按单槽串行检查双槽回收。已修复并用原始事件复核，未放宽原 checker。代码和最小日志随包，原始压缩事件在 OUT/raw_gz。
- 单 seed、行为 RAM 和仿真 Host。未独立探测 banked 专用 parity error 路径，旁路标量 X 另记，专用错误以原 checker、响应和结果核对为限。内部未选请求、预取逐次失败原因和未采集的故障场景为 N/A。无模型内 abort/reset 故障注入，不代表故障覆盖。
- 只执行 R1。本研究未改产品 RTL、软件、Golden、默认配置或旧分支。没有提交、外发、综合、STA、功耗、FPGA 或 release。见 REPRODUCE.md、manifest.json、source.sha256 和 changes.txt。
"""
    if (out/'attempts.json').exists():
        doc+='\n**现场记录**　37 例按最终有效结果计。phase10 206、207 和 phase21_budget 4、5 首次尝试分两批在 runner 退出 143 时中断，原因未确证，未产生最终结果，保留在 OUT/interrupted_1 和 OUT/interrupted_2。四例均在新目录复用同一二进制重跑，未纳入残缺数据。本轮未写入 V1.11 工作区，该目录由其他工作推进，HEAD 与初始 ec0936a3 不同，交付时快照见 manifest.json。V2.1 与研究工作树的 PIN 及产品树另行核对。\n'
    (out/'REPORT_CN.md').write_text(doc)
    shutil.copyfile(kit/'REPRODUCE.md',out/'REPRODUCE.md')

if __name__=='__main__':
    out=Path(sys.argv[1]).resolve()
    data=load(out)
    assert len(data)==35
    for host in [True,False]: figure(out,data,host)
    render(out,data)
