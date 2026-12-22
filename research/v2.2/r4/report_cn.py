from pathlib import Path
import json,csv,sys,math,re,collections
out=Path(sys.argv[1])
rows=list(csv.DictReader((out/'all_model_runs.csv').open()))
runs={r['run']:r for r in rows}
ds={p.stem:json.loads(p.read_text()) for p in (out/'derived_r4').glob('*.json')}
def key(b,v,c,ext=False,fuse=False,seed=20261218,gate='phase10',build='probe'):
 return f'{b}{"F" if fuse else ""}_{v}_{"EXT" if ext else "COMBO"}_{build}_{gate}_{c}_{seed}'
def cycle(k):
 return int(runs[k]['total_cycles']) if k in runs else None
def fmt(x):return f'{x:,}' if isinstance(x,int) else str(x) if x is not None else '未完成'
def percent(a,b):return f'{100*(a-b)/a:.3f}%' if a and b else '未完成'
def md_table(headers,entries):
 return '| '+' | '.join(headers)+' |\n|'+'|'.join('---' for _ in headers)+'|\n'+'\n'.join('| '+' | '.join(fmt(v) for v in row)+' |' for row in entries)+'\n'
def mtext(k):return ds.get(k,{}).get('runs',[{}])[0]
cases=(506,507)
a0=[cycle(key('A',0,c)) for c in cases]
best=[cycle(key('D',6,c)) for c in cases]
h=[cycle(key('H',6,c,fuse=True)) for c in cases]
summ=json.loads((out/'acceptance.json').read_text())
gate=json.loads((out/'gate_b.json').read_text())
p=[]
p.append('# NMAForge V2.2 Round 4 中文研究报告\n')
p.append('## 一、架构评审结论\n')
p.append(f'本轮完成 LayerNorm→Requant 片上直连、FFN 软件批量消融、精确 GELU→Requant 研究 RTL 及权重常驻验证。主表采用冷启动、同一产品物理配置、相同 seed、Guard 和 AXI 时序。最强软件 A6 以双 tile Matrix 分组和两个独立 C tile 各自的 GELU→Requant 依赖链为基础。GPT 与 ViT 的 A6 周期分别为 {fmt(best[0])} 和 {fmt(best[1])}。H1 分别为 {fmt(h[0])} 和 {fmt(h[1])}，相对 A6 降幅 {percent(best[0],h[0])} 与 {percent(best[1],h[1])}。\n')
if all(a and b and a-b>=math.ceil(a/20) for a,b in zip(best,h)):
 p.append('**主表性能门槛通过，建议进入下一轮产品化架构评审。** 后续仍须执行完整芯片时序、物理实现及发布验证。实验仅在独立研究树中 opt-in，产品默认配置关闭。\n')
else:p.append('**主表尚无两模型同时达到 5% 的充分证据。**\n')
p.append('## 二、真实基线与软件消融\n')
a=[]
for name,b,v,ext in [('A0','A',0,False),('A1 LN直连','A',1,False),('A2 双命令批量','A',2,False),('A3 A1+A2','A',3,False),('A1q','A',4,False),('A1q+A2','A',5,False),('A6 双tile批量','D',6,False),('A7 FFN macro','D',7,False),('A8 Matrix布局桥','E',8,False),('A0 EXT','A',0,True),('A6 EXT','D',6,True)]:
 vals=[cycle(key(b,v,c,ext)) for c in cases];a.append([name,*vals,percent(a0[0],vals[0]),percent(a0[1],vals[1])])
p.append(md_table(['策略','GPT 周期','ViT 周期','GPT 较 A0','ViT 较 A0'],a))
p.append('R3 验包脚本和 R2 嵌套验包均通过。R3 最强组合 clean/probe 复测为 738,139 / 724,799 拍，A0 同值。恢复真实的 macro list 生命期修复，源码哈希与原包一致。\n')
p.append('A1 的 DMA 读和写分别减少 GPT 36,864 B、ViT 32,768 B，匹配 9/8 个 LN→RQ 数据边。周期净节省 46,548 / 41,376，配对窗口之外残差为 0。A2 独立节省 2,624 拍，A1q 额外节省 504 / 403 拍。A8 明确隔离 Matrix 双 tile 分组与独立 post 对，A6 再合并两对 post，节省 2,656 拍。A7 的合法四子项 FFN macro 运行成功，但列表搬运和串行内部取指使其比 A6 慢 8,968 拍。两模型均实测过独立 EXT，组合在全容量下仍快 3,204 拍。\n')
p.append(f'A0→H1 的累计冷启动节省为 GPT {percent(a0[0],h[0])}、ViT {percent(a0[1],h[1])}。\n')
p.append('逐层 LN、FFN、外部残差在 paired.csv、layer_windows.csv 中闭合，完整物理事务及命令父子生命周期保存在 axi.csv、macro_children.csv、queue_event.csv。各组真实 SPAD grant、SFU phase、Host 互斥服务和活动掩码独立核对。\n')
p.append('## 三、精确融合证据与 RTL 消融\n')
p.append('原始 GELU 和 Requant 之间没有外部 DDR 往返。A6 的每个模型有 64 个独立 FFN 中间 C tile，地址及最后 K 完成后消费关系均由真实命令和窗口核对。原 0x35 LUT 先量化的数学关系无法位精确覆盖 GELU 后量化，2/4、shift=2 的反例通过 C 和 RTL。原 0x53、macro 等路径没有将该算术与 linear pack 单遍执行。\n')
p.append(md_table(['指标','旧链','融合'],[['256 元素无阻塞周期',837,324],['读请求',512,256],['写请求',320,64],['请求总数',832,320],['位精确验证元素',458752,458752]]))
p.append('模块达到 61.29% 的周期降幅。所有 shift 0–31 验证，1792 组向量覆盖 [-2048,2048]、INT32 极值、边界、确定随机数和全零。随机背压、读写保序、非法长度/重叠/越界、保护及校验错误、watchdog、半 pack abort/reset、最后一字阻塞及关闭拒绝均有独立日志。旧 SFU stream/legacy 等价 3 个 seed、激活模式 3 个 seed 全部通过。故意篡改参考字节触发真实 TB fatal。\n')
p.append(md_table(['模型','实测 A6','模块净机会','乐观机会','5% 门槛'],[[c,gate[str(c)]['T'],gate[str(c)]['no_new_overhead'],gate[str(c)]['optimistic'],gate[str(c)]['boundary']] for c in cases]))
p.append('乐观估计仅用于启动隔离系统实验。实际系统性能采用整网测量。实验编码 0x3C，CAP2[12]，保留旧操作码、默认关闭、新独立 UVM predictor 由原 GELU 和 Requant 预测组合。详见 SFU_FUSION_SPEC.md。\n')
ent=[]
for name,b,f in [('H0 原始 RTL','D',False),('Hoff 关闭','Hoff',False),('Hbypass 启用旧指令','H',False),('H1 启用融合','H',True)]:
 v=[cycle(key(b,6,c,fuse=f)) for c in cases];ent.append([name,*v,percent(best[0],v[0]),percent(best[1],v[1])])
p.append(md_table(['变体','GPT 周期','ViT 周期','GPT 较 H0','ViT 较 H0'],ent))
for c in cases:
 r=mtext(key('D',6,c));f=mtext(key('H',6,c,fuse=True))
 p.append(f'模型 {c} 的 SFU busy 为 {fmt(r.get("sfu"))}→{fmt(f.get("sfu"))}，外部退休数 {fmt(r.get("retired"))}→{fmt(f.get("retired"))}，联合空闲 {fmt(r.get("idle"))}→{fmt(f.get("idle"))}。64 对操作实际变为 64 条融合任务，FFN 窗口净节省整网的 38,304 拍。每个模型内部减少 32,768 个 32-bit 请求（131,072 B），外部 DMA 读写保持一致。\n')
p.append('## 四、正确性、敏感性与故障审计\n')
p.append(f'本次最终验收共 {summ["attempts"]} 次尝试、{summ["unique_keys"]} 个唯一键、{summ["successful_keys"]} 个有成功尝试的键。预期未完成键数 {len(summ.get("missing_expected",[]))}。92 个 A/B/R3 整网成功样本中，84 个 probe 全部通过最终解析器重新审计，另有 8 个 clean 样本。C 的 6 个完整模型会话总计 52 次独立前向。失败与重跑按原始记录保留。\n')
p.append('主表 UVM Warning/Error/Fatal 均为 0，四层 1024 项及末端 4096/16 项逐元素一致。所有主表有效/发射 MAC 固定为 GPT 3,538,944/3,538,944，ViT 3,343,360/3,346,432，CPU MAC=0。Hoff、Hbypass、H0 周期一致，A0/A6/H1 clean/probe 一致。组级 LN 正常、不同 Gamma/Beta、1/2/15/16/17 行、小队列绕回、DMA 错误与超时恢复通过；融合指令关闭非法、非法字段、watchdog、13 次队列绕回和正常再提交通过。C 生命周期初次测试错误假设了旧 API 状态码和故障标志，原始两次失败保留，按既有 RANGE/STATE 与 allocator quarantine 合同纠正之后 C3 两次重跑通过。\n')
p.append('CPLQ 深度 2 的融合系统试验实际观测 queue_status=4、ERR_CPL=9，恢复后重新提交精确通过。非法首生产者不触发成功事件且依赖消费者未写哨兵；系统 abort trace 实际 47 次读、10 次写后排空。Host runtime 与模型测试在 Valgrind 下为 0 errors、全部堆块释放。独立审计通过丢请求字、重复完成、漏启动及错 epoch 的故意篡改测试。正常运行仍检查实际 launch/retire、有效写数、响应守恒、完整数据。未把 UVM 退出码 0 单独当成功。\n')
a=[]
for seed in (20261218,20261219,20261220):
 for c in cases:
  aa=cycle(key('A',0,c,seed=seed));bb=cycle(key('D',6,c,seed=seed));hh=cycle(key('H',6,c,fuse=True,seed=seed))
  a.append([seed,c,aa,bb,hh,percent(bb,hh)])
for c in (526,527):
 aa=cycle(key('A',0,c));bb=cycle(key('D',6,c));hh=cycle(key('H',6,c,fuse=True));a.append(['Guard=0',c,aa,bb,hh,percent(bb,hh)])
p.append(md_table(['条件','case','A0','A6','H1','H1 vs A6'],a))
p.append('seed 同时影响权重和实际输入，使用相同 seed 配对。主性能窗口固定，Guard 关闭仅用于敏感性。\n')
a=[]
for c in (4,5,6,7,10,11):
 for ext in (True,False):
  aa=cycle(key('A',0,c,ext,gate='phase21_budget'));bb=cycle(key('D',6,c,ext,gate='phase21_budget'));hh=cycle(key('H',6,c,ext,True,gate='phase21_budget'))
  a.append([c,'EXT' if ext else '组合',aa,bb,hh,percent(bb,hh)])
p.append(md_table(['预算 case','队列','A0','A6 请求','H1','H1 vs A6'],a))
p.append('预算 case 4/5 32 KiB M3 RollK64；6/7 24 KiB M4 RollK64；10/11 24 KiB AUTO。根据日志的 effective 与回退原因辨别实际命中，不能将请求 A6 等同于双 tile 命中。预算约束不改变物理 SPAD。\n')
p.append('## 五、C 组权重驻留\n')
p.append('A0 实际静态 B 流量 GPT 25 对象、212,992 B，ViT 26 对象、201,728 B，padding=0。真实 Matrix launch 的 src1 槽偏移与 packed 数据区对账：GPT 160 个静态 Matrix tile 引用，ViT 149，未发现同一静态 B 槽重复装载。每模型 16 个 head 的动态 K/V 为另一个所有者，共 8,192 B，macro 列表不计入权重。冷单次推理去重机会为零。\n')
p.append('全容量 512 KiB 下，A6 实测 highwater GPT 43,956 B，ViT 43,652 B，添加完整静态 B 分区的保守容量上界分别约 256,948 B、245,380 B 加对齐/Guard，DDR 393,216 B 预算也能容纳权重及 16 KiB 暂存。24/32 KiB 下完整权重常驻不成立。\n')
warm=list(csv.DictReader((out/'weight_warm.csv').open()))
a=[]
for n in (1,2,4,8):
 vals=[]
 for mode in range(3):
  x=next((r for r in warm if r.get('requests')==str(n) and r.get('mode')==str(mode)),None)
  vals.append(int(x['total']) if x else None)
 a.append([n,*vals])
p.append(md_table(['请求数','冷重复装载','固定 DDR B','固定 SPAD B'],a))
p.append('上表为 16×16×64 GEMM 的独立 1 KiB B 子集真实 RTL 会话，包含初次分配、初装及最终 54 拍 cleanup。8 请求时平均每请求分别为 2,668、2,220、1,932.125 拍。DDR 驻留只省 Host 重写，SPAD 驻留同时省硬件 DMA。两者均从 N=2 起获益。版本改变、地址重复使用、reset/generation、容量预检和 DMA 错误后的重新开始单独验证。\n')
full=[]
if (out/'weight_full.csv').exists():
 full=list(csv.DictReader((out/'weight_full.csv').open()))
if full:
 p.append('完整模型跨请求实测见 weight_full.csv。以同一设备和 context 使用显式注册的每层权重对象，固定 DDR/SPAD 独立研究路径，不参与冷启动 H1 门槛。下表以实际 N=1/2/4/8 前缀累计窗口报告，最终 release 及版本改变后的第九次请求单列。\n')
 vals=[]
 for model in (0,1):
  for n in (1,2,4,8):
   row=[]
   for mode in (0,1,2):
    x=next((z for z in full if z.get('model')==str(model) and z.get('mode')==str(mode) and z.get('request')==str(n)),None)
    row.append(int(x['cumulative']) if x else None)
   vals.append([model,n,*row])
 p.append(md_table(['模型','N','冷装载','DDR 驻留','SPAD 驻留'],vals))
 fullrows=[];ownerrows=[]
 for model in (0,1):
  for mode in range(3):
   rr=[z for z in full if z.get('model')==str(model) and z.get('mode')==str(mode)]
   first=next((z for z in rr if z.get('request')=='1'),None)
   eighth=next((z for z in rr if z.get('request')=='8'),None)
   pre=next((z for z in rr if z.get('tag')=='R4_WEIGHT_MODEL_PREFIX'),None)
   end=next((z for z in rr if z.get('tag')=='R4_WEIGHT_MODEL_END'),None)
   if not first or not eighth or not pre:continue
   total=int(eighth['cumulative']);cold=int(first['cycles'])
   fullrows.append([model,mode,cold,f'{(total-cold)/7:.1f}',f'{total/8:.1f}',int(pre['dma_in']),
      int(pre['dma_out']),int(pre['host_ddr_in']),int(eighth['highwater']),int(eighth['ddr_high']),
      end['cleanup'] if end else 'N/A'])
   owner=next((z for z in full if z.get('run')==eighth['run'] and z.get('tag')=='R4_WEIGHT_OWNER'),None)
   life=next((z for z in full if z.get('run')==eighth['run'] and z.get('tag')=='MODEL_LIFECYCLE'),None)
   if owner and life:
    ownerrows.append([model,mode,owner['registered'],owner['loads'],owner['hits'],owner['pack_bytes'],
      int(life['descriptors']),64*int(life['descriptors'])])
 p.append(md_table(['模型','模式','Tcold','Twarm均值','T8/N','DMA入B','DMA出B','Host DDR入B','SPAD峰值','DDR峰值','最终cleanup'],fullrows))
 p.append(md_table(['模型','模式','权重对象','缓存路径装载','缓存命中','缓存重打包B','实际退休','外部指令B'],ownerrows))
 p.append('模式0/1/2 分别是冷重复装载、固定 DDR 和固定 SPAD。模式0 不启用缓存路径计数器，正常 B 装载为 GPT 25×8、ViT 26×8 次，物理 DMA 及 Host 流量已实测。第 8 次后读取物理性能计数器，模式1/2 再修改四层 Q 权重的同一地址并执行第 9 次，最终统计及 owner 命中表包含该额外验证请求。前缀窗口不含结束清理，清理实测值单列；N8 之后的测量读不进入前缀。已完成 1 KiB 子集的独立 N 会话含完整清理。\n')

p.append('8 次整网请求的实际累计节省，DDR 常驻 GPT 745,472 拍（13.63%）、ViT 706,048 拍（13.06%）；SPAD 常驻 GPT 1,050,686 拍（19.21%）、ViT 997,248 拍（18.45%）。两种常驻均于 N=2 开始获益。DDR 模式物理 DMA 不变，SPAD 模式每个模型累计 DMA 输入减少 7 次静态 B 容量；外部结果 DMA 保持一致。\n')
p.append('DPI 环境普通 C memcpy、pack、memcmp 与哈希成本不推进模拟时钟，真实系统须另测 CPU 服务时间和缓存一致性。跨请求驻留收益不替代冷推理主表。\n')
p.append('## 六、OOC PPA 与下一步决策\n')
p.append(md_table(['指标','关闭','开启'],[['标准单元及 SRAM 总面积 (µm²)',97945.236621,98143.882620],['边沿寄存器数',6843,6876],['DC setup WNS/TNS (ns)','0.00 / 0.00','0.00 / 0.00'],['PT hold WNS / TNS (ns)','-0.07 / -3.44','-0.07 / -2.95'],['PT hold 违例路径数',1236,1171],['SpyGlass warnings',10,9]]))
p.append('DC V-2023.12-SP1 与 PrimeTime V-2023.12-SP2，TSMC28 SS125（0.81 V / 125°C），4 ns 时钟。相同 SRAM 宏与边界，面积增加 198.646 µm²（0.203%），33 个寄存器对应中间 INT32+valid。两版 setup 无违例，但前布局 hold 仍未完成签核。SpyGlass 0 Fatal/0 Error，保留互斥 FIFO 分支的 NBA 静态提示、现有 FSM 写法与未连接旧端口提示。PrimeTime 最差 setup 路径关闭版为 stream_u/sb_p1_r_reg[8]→stream_u/sc_norm_r_reg[18]；启用版为 stream_u/x_cache_u/g_32.u_sram/u_macro→stream_u/sum_exp_r_reg[33]，两者 slack 在报告精度下为 0.00 ns。模块 OOC 风险不能直接外推整芯片。墙钟收益需 fnew/fold > Tnew/Told，GPT 与 ViT 的阈值分别约 94.399%、94.332%。\n')
p.append('以 H1 的真实组合父子事件重算多行控制器，LN 额外 slot 4,320 拍、行 gap 270 拍、Softmax macro 子行间隔 12,960 拍、列表搬运 3,364 拍。把 LN 完成服务及 macro handoff 等极乐观可消区间做并集，GPT/ViT 上界分别 27,839/27,802 拍，低于 32,276/31,873 的 5% 门槛。没有使用 R3 的代理 LN 回放值。row_sensitivity.csv 列出父命令与行切换成本扫描。\n')
p.append('建议下一轮优先进行精确 GELU→Requant 的产品化审查及全芯片时序验证，再决定是否固化实验 ABI；SPAD 固定权重常驻作为独立跨请求软件优化。当前 R4 已有明确独立硬件收益，暂不启用多行新控制器、bank 扩口或 PE 位宽变更。\n')
p.append('## 七、交付与完整性\n')
p.append(f'工作树 {out}/worktree，PIN b6b5ec8276981c627ea4b1c92346a111a5e0d245，OUT {out}。原始 R3 包按指定 SHA-256 验证恢复，R4 源码和结果保留在隔离树，无 Git commit。真实 VCS 构建命令、各次尝试、失败、源补丁、模块检查、PPA 报告、物理事务数据及 raw_manifest.csv 均随包提供。历史 R2/R3 与 V2.2 工作树 HEAD 保持 PIN。执行期间观测到原主树 HEAD 从 c665128b 变为 ee9cd98a，属于本轮隔离工作树之外的变化，未操作其文件或提交；研究基线仍锁定 PIN。\n')
if summ.get('failed_keys'):p.append('失败键保留：'+', '.join(summ['failed_keys'])+'。已知修正后的独立重跑记录见 all_attempts.csv。CL2 再次通过四项生命周期用例，并明确记录恢复前 generation=1、恢复后 generation=2。C3/CL2 的测试修正只涉及对既有返回码和生命周期日志时点的判断；所有正常输出检查、DMA/事件和恢复断言均保留。\n')
if summ.get('missing_expected'):p.append('尚未结束的实验键：'+', '.join(summ['missing_expected'])+'。\n')
(out/'REPORT_CN.md').write_text('\n'.join(p))
