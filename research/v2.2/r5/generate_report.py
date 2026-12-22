from pathlib import Path
from collections import defaultdict
import csv,json,os,re
o=Path(os.environ['OUT'])
def read(n):return list(csv.DictReader((o/(n+'.csv')).open()))
models=read('model_results');attempts=read('all_attempts');sessions=read('sessions')
def find(v,f,c,seed,gate,ext):
    return next((r for r in models if r['base']=='R5V3' and int(r['r5'])==v and (r['fuse']=='True')==f and int(r['case'])==c and r['build']=='probe' and int(r['seed'])==seed and r['gate']==gate and (r['external_only']=='True')==ext),None)
def delta(a,b):return 100*(int(a)-int(b))/int(a)
def table(h,lines):
    return '\n| '+' | '.join(h)+' |\n| '+' | '.join(['---']*len(h))+' |\n'+'\n'.join('| '+' | '.join(map(str,r))+' |' for r in lines)+'\n'
s=[(o/'REPORT_CN_base.md').read_text()]
s.append('## 六、随机种子、Guard 和预算敏感性\n')
rr=[]
for seed,c,gate,ext in [(s,c,'phase10',False) for s in (20261218,20261219,20261220) for c in (506,507)]+[(20261218,c,'phase10',False) for c in (526,527)]+[(20261218,c,'phase21_budget',c>=6) for c in (4,5,6,7,10,11)]:
    h=find(0,True,c,seed,gate,ext);a=find(6,False,c,seed,gate,ext);b=find(6,True,c,seed,gate,ext)
    if not (h and a and b):rr.append([gate,c,seed,'EXT' if ext else '组合','待验证','待验证','待验证','待验证','待验证','待验证']);continue
    rr.append([gate,c,seed,'EXT' if ext else '组合',h['total_cycles'],a['total_cycles'],b['total_cycles'],b['effective'],f"{delta(h['total_cycles'],b['total_cycles']):.3f}%",f"{delta(a['total_cycles'],b['total_cycles']):.3f}%"])
s.append(table(['gate','case','seed','队列','H1','新SW','新F','effective','较H1降幅','融合独立降幅'],rr))
s.append('预算 32 KiB 使用原 R4 组合队列最快路径，24 KiB 使用原 R4 EXT（历史实测较组合快约 7344 拍）。预算不改变物理 SPAD。R5 请求 X 在不满足完整 K/容量时选择 transient L，状态只保留至下一 LN 完成后释放，保证旧 GEMM 工作区。effective=4 表示该局部驻留，effective=0 表示原路径。所有数据均使用同 case 的 H1 作分母。Guard=0 仅作敏感性。实际六个预算 case 各净省 23736 拍、DMA 输入少 32768 B，SPAD 高水位完全等于 H1：32 KiB 31140/30836 B，24 KiB 23972/23668 B。受限路径的独立融合差为 39168 拍（旧滚动 K64 的逐 tile 发布节奏与全容量 A6 不同）。\n')
s.append('## 七、冷暖会话与版本变更\n')
by=defaultdict(list)
for x in sessions:
    if x['tag'] in ('R4_WEIGHT_MODEL','R4_WEIGHT_MODEL_PREFIX','R4_WEIGHT_MODEL_END','R4_WEIGHT_OWNER'):by[x['run']].append(x)
rr=[]
for key,rows in sorted(by.items()):
    pre=next(x for x in rows if x['tag']=='R4_WEIGHT_MODEL_PREFIX');end=next(x for x in rows if x['tag']=='R4_WEIGHT_MODEL_END');own=next(x for x in rows if x['tag']=='R4_WEIGHT_OWNER')
    req=[x for x in rows if x['tag']=='R4_WEIGHT_MODEL']
    total=int(end['total']);n=int(pre['count'])
    warm=sum(int(x['cycles']) for x in req[1:])/max(1,len(req)-1) if len(req)>1 else 0
    rr.append([pre['r5'],pre['model'],pre['mode'],pre['case'],n,req[0]['cycles'],f'{warm:.1f}' if len(req)>1 else '—',
       pre['cycles'],end['cleanup'],total,f'{total/n:.1f}',end['dma_in'],end['dma_out'],end['host_ddr_in'],
       req[-1]['highwater'],own['loads'],own['hits']])
s.append(table(['R5','模型0/1','权重模式','case','N','Tcold','Twarm均值','前缀','清理','会话总拍','每请求','DMA入','DMA出','Host DDR入','SPAD峰值','装载','命中'],rr))
stable={}
for key,rows in by.items():
    pre=next(x for x in rows if x['tag']=='R4_WEIGHT_MODEL_PREFIX')
    if int(pre['case'])>=12:continue
    end=next(x for x in rows if x['tag']=='R4_WEIGHT_MODEL_END')
    req=[x for x in rows if x['tag']=='R4_WEIGHT_MODEL']
    stable[int(pre['r5']),int(pre['model']),int(pre['mode']),int(pre['count'])]=(int(end['total']),sum(int(x['cycles']) for x in req[1:])/max(1,len(req)-1))
pairs=[]
for n in (1,8):
    for model in (0,1):
        for mode in (0,1,2):
            if (0,model,mode,n) not in stable or (6,model,mode,n) not in stable:continue
            h,hw=stable[0,model,mode,n];x,xw=stable[6,model,mode,n]
            pairs.append([n,model,mode,h,x,h-x,f'{delta(h,x):.3f}%',f'{hw:.1f}' if n>1 else '—',f'{xw:.1f}' if n>1 else '—'])
s.append(table(['N','模型','权重模式','H1完整会话','X完整会话','节省拍','降幅','H1暖均值','X暖均值'],pairs))
s.append('权重模式 0/1/2 为原 R4-C 冷重复装载、固定 DDR、固定 SPAD。会话入口包含首装、预打包、注册、每请求不同输入、完整四层和最终 Golden 对比、最终回收与哨兵。N=1 和 N=8 为独立会话，case 13/14/16/17 为额外 N=2 同地址权重变更与失效重装，case 19/20/22/23 为两次稳定请求的独立 probe 窗口；版本验证不计入正常 N=8 吞吐分子。H1 与最终 R5_X 同模式配对；暖推理收益不乘到单次前向。原 R4-C 第九次版本重查和原始分母保留于嵌套包。\n')
if (o/'warm_windows.csv').exists():
    data=read('warm_windows')
    s.append('### 冷与稳定暖请求的独立物理窗口')
    s.append(table(['样本','请求','周期','联合空闲','Matrix','SFU','DMA','CP','Host数据DDR','Host poll','Host delay'],[[x.get(k,'0') for k in ('run','request','cycles','idle','matrix','sfu','dma','cp','host_DDR','host_poll','host_delay')] for x in data]))
    s.append('这些独立窗口以原 obs_start/obs_stop 覆盖真实前向，owner 初始注册与最终回收计入上表完整会话。warm_ops.csv、warm_host.csv、warm_axi.csv 和 warm_layers.csv 记录逐请求 opcode、源/目的地址、真实 Host 互斥服务、AXI burst 与每层时间。')
    for x in data:
        if x['r5']=='6' and x['case'] in ('20','23') and x['request']=='2':
            name='GPT' if x['case']=='20' else 'ViT'
            s.append(f"{name} 最快 SPAD 权重稳定暖请求实测 {x['cycles']} 拍，联合空闲 {x['idle']}，SFU {x['sfu']}、Matrix {x['matrix']}、DMA {x['dma']}，Host 数据 DDR {x.get('host_DDR','0')}、poll {x.get('host_poll','0')}。暖请求的物理计算忙时间仍以 SFU 为大，Host poll 和计算活动有重叠，其全部时间不能视为可独立节省的硬件停顿。")

s.append('## 八、故障、恢复和审计\n')
rr=[]
for x in attempts:
    if x['gate'] not in ('r5_fault','r4_fusion','r4_chain_fault','r4_cpl_full','r4_cache_life','phase21_gemm','r5_wide'):continue
    rr.append([x['key'],x['attempt'],'PASS' if x['ok']=='True' else 'FAIL',x['rc'],x['warning'],x['error'],x['fatal']])
s.append(table(['样本键','尝试','结果','rc','UVM W','UVM E','UVM F'],rr))
s.append('定向故障由合法 driver 寄存器接口注入。Matrix col=3 的有效写、Residual 部分写和 LN 接受读时均有被动 phase 证据和真实 DUT abort，X 切换前超时不发布新有效索引，切换后的旧 generation 被拒绝。复现日志记录旧/新 generation 及恢复后的完整 GPT 四层和最终 logits。原 H1 pack、CPL 背压、DMA/timeout/reset 单独定向。异常产生的部分写前缀整体失效。mutation_checks.log 使用实际 probe 账本反测错列、丢读、陈旧 X、错 shift、漏完成，五项均被独立审计拒绝。额外 R5N 实际 VCS 合法描述符试验故意交换两列输入以及误用 shift=4，原 C 逐字参考分别在 c[i]==ref[i] 和 residual memcmp 处拒绝；这两条预期 FAIL 独立列入 intentional_negative.json，未计入正常性能样本。宿主严格编译和 Valgrind 通过；干净树恢复和 Host 重建通过。旧 SFU 三 seed 每组 491 数值、60 故障用例与 108 激活模式用例全部通过，顶层 ai_smoke 与 AI_RANDOM_CASES=20 seeded 回归均为 TEST PASS。R4 ZIP 解包未恢复 module_vcs.sh 执行位导致一次旧模块编译入口 permission denied，通过显式 bash 调用，在独立 retry 路径修复。原始失败和修正重跑均作为独立日志保留。\n')
s.append('## 九、综合与时序评估\n')
s.append('OOC 精确复现 R4 SS125 面积 97945.236621→98143.882620 µm²、边沿寄存器 6843→6876。SS125 4 ns setup 两版无违例；hold WNS/TNS 为 -0.07/-3.44→-0.07/-2.95 ns。FFM40 快角 hold WNS/TNS 为 -0.10/-276.42→-0.10/-278.16 ns，尚未完成 hold 收敛。完整顶层使用 ai_accel_top、asic_product 参数、相同 SS125 库、4 ns 原顶层 SDC、相同综合力度，并进行 FFM40 快角评估。无物理布线和 CTS，不能当作 signoff。\n')
def globaltiming(path):
    if not path.exists():return '未取得'
    txt=path.read_text(errors='replace');ss=[]
    for typ in ('setup','hold'):
        m=re.search(r'No '+typ+r' violations found',txt,re.I)
        if m:ss.append(typ+' 无违例');continue
        m=re.search(typ+r' violations.*?WNS\s+([-\d.]+).*?TNS\s+([-\d.]+).*?NUM\s+(\d+)',txt,re.I|re.S)
        ss.append(typ+(' '+ '/'.join(m.groups()) if m else '详见原报告'))
    return ' / '.join(ss)
rr=[]
for i in (0,1):
 p=o/f'top_ppa_{i}';area=p/'reports/area_hier.rpt';qor=p/'pt_qor.rpt'
 m=re.search(r'Total cell area:\s*([\d.]+)',area.read_text()) if area.exists() else None
 rr.append([i,m[1] if m else '未取得',globaltiming(qor),globaltiming(p/'pt_fast_qor.rpt')])
s.append(table(['顶层融合','面积µm²','SS125 WNS/TNS/NUM','FFM40 WNS/TNS/NUM'],rr))
if (o/'top_ppa_audit.csv').exists():
    pp=read('top_ppa_audit')
    s.append(table(['融合','角','叶级单元','组合单元','时序单元（不含宏）','SRAM宏','未映射','setup未测','hold未测','removal违例'],[[x[k] for k in ('mode','corner','leaf_cells','comb_cells','seq_cells_excluding_macros','macros','unmapped','setup_untested','hold_untested','removal_violated')] for x in pp]))
    for x in pp:
        s.append(f"融合={x['mode']} {x['corner']} 最差 setup：{x['setup_start']} → {x['setup_end']}，slack {x['setup_slack']} ns。最差 hold：{x['hold_start']} → {x['hold_end']}，slack {x['hold_slack']} ns。")
    if len(pp)==4:
        p0=next(x for x in pp if x['mode']=='0' and x['corner']=='SS125')
        p1=next(x for x in pp if x['mode']=='1' and x['corner']=='SS125')
        a0,a1=float(p0['area_um2']),float(p1['area_um2'])
        s.append(f"完整顶层面积变化 {a1-a0:+.3f} µm²（{100*(a1-a0)/a0:+.4f}%），SRAM 宏面积 {float(p0['macro_area_um2']):.3f}→{float(p1['macro_area_um2']):.3f} µm²。两版 DC 均无未映射单元，PT check_timing 原报告无未约束端点警告。SS125 全局 hold NUM 包括 reset removal，按 analysis coverage 单独列出；FFM40 有独立 reg→reg hold 检查。未测试检查仍需作进一步物理时序/约束覆盖审计。")
s.append('NUM 为 PT 对相应全局时序类别的违例计数。WNS/TNS 中 0 表示该类别没有负 slack，实际正 slack 见路径报告。墙钟最低频率比已在第五节列出。实际产品默认启用仍须通过 hold/removal、约束覆盖与架构评审。\n')
s.append('## 十、交付与结论\n')
a=json.loads((o/'acceptance.json').read_text())
s.append(f"实验尝试 {a['attempts']} 次、成功 {a['successful_attempts']} 次、预期唯一键 {a['expected_unique']}、成功键 {a['successful_keys']}、未成功键 {len(a['missing'])}。失败记录 {a['failed_attempts']}，关联重跑见 all_attempts.csv、acceptance.json。编译初次 C sign-conversion 和 DPI package 层次引用错误已独立修复。数据边分析初稿仅据复用地址分类会把前一 GEMM 的 16 KiB stage 算成 skip，修正为必须发生于最后 Matrix 完成之后；保留 edges_before_lifetime_fix.csv 并重新审计，原始 trace 未改变。保留原始日志。\n")
s.append('另在独立 source_replay 中从实际 R5_probe 源码快照重建 VCS，GPT R5_X 再次 PASS，实测 540745 拍，未并入 150 次正式矩阵。\n')
s.append(f"OUT {o}，WT {o}/worktree，PIN b6b5ec8276981c627ea4b1c92346a111a5e0d245。归档含 R4 完整恢复链、源码增量及摘要、真实构建、全部实验原始日志和被动 trace、数值和性能分析器、一键复跑脚本及综合时序报告。未提交 Git。\n")
s.append('建议 R5_X 作为全容量研究基线，低预算根据真实有效策略选择 transient L，保留默认关闭的 H1 融合。Residual 地址映射的立项前提已由合法宽输出与片上直连证据推翻，维持 HOLD。本轮止于 R5 等待架构评审。\n')
(o/'REPORT_CN.md').write_text('\n'.join(s))
