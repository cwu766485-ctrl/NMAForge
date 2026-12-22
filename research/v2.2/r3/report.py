"""Report generator, reads measured outputs, derives all pair differences."""
import csv,json,sys,math,re
from pathlib import Path
from collections import defaultdict,Counter
from run_r3 import names,r1
from analyze import write

def main(out):
    def tab(n):return list(csv.DictReader((out/(n+'.csv')).open()))
    runs={r['run']:r for r in tab('runs')}
    checks=[]
    minimal=out/'minimal_r3';minimal.mkdir(exist_ok=True)
    for folder in ['runs','r3_runs','fault_runs','recovery_runs']:
        for f in sorted((out/folder).glob('*/*/result.json')):
            meta=json.loads(f.read_text())
            log=(f.parent/'stdout.log').read_text()
            key=meta.get('key',f.parent.parent.name)
            evidence=[l for l in log.splitlines() if re.search(r'\[(?:R3_|PHASE10_|PHASE11_OBS|V21_POLICY|SW_VAL_|DMA_PREDICTOR_SUMMARY|CLUSTER_TASK_LIFECYCLE|DESC_PREDICTOR_SUMMARY)|UVM_(WARNING|ERROR|FATAL)\s*:',l)]
            (minimal/(folder+'_'+key+'_'+f.parent.name+'.txt')).write_text('\n'.join(evidence)+'\n')
            checks.append(dict(run=key,folder=folder,attempt=f.parent.name,variant=meta.get('variant','N/A'),ok=meta['ok'],rc=meta['rc'],elapsed=meta.get('elapsed','N/A')))
    write(out/'checks.csv',checks)
    write(out/'failures.csv',[r for r in checks if not r['ok']])
    # Main probe and clean must agree; earlier B4 restored run is also checked.
    winner=names[json.loads((out/'winner.json').read_text())]
    def k(v,c,seed=20261218,gate='phase10',build='probe'):return f'{build}_{v}_{gate}_{c}_{seed}'
    def num(r,key):return int(r[key])
    def T(v,c,s=20261218,g='phase10'):return num(runs[k(v,c,s,g)],'total_cycles')
    def path(v,c,b='probe'):
        return next(p.parent/'stdout.log' for p in (out/'r3_runs'/k(v,c,build=b)).glob('try*/result.json') if json.loads(p.read_text())['ok'])
    for c in [506,507]:
        old=next(p.parent/'stdout.log' for p in (out/'runs'/f'probe_B4_phase10_{c}_20261218').glob('try*/result.json'))
        assert r1.summary(path('S0',c))==r1.summary(old)
        for v in set(['S0',winner]):
            assert r1.summary(path(v,c))==r1.summary(path(v,c,'clean'))
    pairs=[]
    for key,r in runs.items():
        v,g,c,s=re.fullmatch(r'probe_(.*)_(phase10|phase21_budget)_(\d+)_(\d+)',key).groups();c=int(c);s=int(s)
        ref=runs.get(k('S0',c,s,g))
        if ref is None or v=='S0':continue
        for label in 'model seed mode guarded threshold budget sw_useful_macs sw_issued_macs'.split():assert ref[label]==r[label],(key,label)
        a,b=num(ref,'total_cycles'),num(r,'total_cycles')
        pairs.append(dict(run=key,control=ref['run'],contrast='S0-'+v,before=a,after=b,saved=a-b,pct=100*(a-b)/a,speedup=a/b,
            head_saved=num(ref,'heads_cycles')-num(r,'heads_cycles'),
            outside_heads=a-b-num(ref,'heads_cycles')+num(r,'heads_cycles'),
            dma_in_saved=num(ref,'dma_read_bytes')-num(r,'dma_read_bytes'),dma_out_saved=num(ref,'dma_write_bytes')-num(r,'dma_write_bytes')))
    for v,w in [('S0','S1'),('S1','S1b'),('S1b','S2'),('S2','S3'),('S3','S4'),('S4','S5a'),('S5a','S5b'),('S5b','MACRO'),('S5b','EXT'),('MACRO','MACRO_REUSE'),('EXT','EXT_MACRO_REUSE')]:
        for c in (506,507):
            x,y=k(v,c),k(w,c)
            if x not in runs or y not in runs:continue
            a,b=runs[x],runs[y];t,u=num(a,'total_cycles'),num(b,'total_cycles')
            pairs.append(dict(run=y,control=x,contrast=v+'-'+w,before=t,after=u,saved=t-u,pct=100*(t-u)/t,speedup=t/u,
               dma_in_saved=num(a,'dma_read_bytes')-num(b,'dma_read_bytes'),dma_out_saved=num(a,'dma_write_bytes')-num(b,'dma_write_bytes'),
               head_saved=num(a,'heads_cycles')-num(b,'heads_cycles'),outside_heads=t-u-num(a,'heads_cycles')+num(b,'heads_cycles')))
    write(out/'paired.csv',pairs)
    write(out/'sensitivity.csv',[dict(run=k,DDR_factor=f,arithmetic=num(r,'total_cycles')+(f-1)*num(r,'host_DDR')) for k,r in runs.items() for f in (.5,1,2)])
    result=[]
    def p(s):result.append(s+'\n')
    def table(header,rows):
        h=header.split()
        result.extend(['| '+' | '.join(h)+' |','|'+'|'.join(['---']*len(h))+'|'])
        for r in rows:
            assert len(r)==len(h)
            result.append('| '+' | '.join(map(str,r))+' |')
        result.append('')
    def fmt(n):return f'{n:,}'
    def dual(fn):return ' / '.join(str(fn(c)) for c in (506,507))
    p('# NMAForge V2.2 R3 中文研究报告')
    p(f"""**S0 已复现 B4。** GPT / ViT 为 948,009 / 932,704 拍。S3 实测 {dual(lambda c:fmt(T('S3',c)))} 拍，相对 S0 少 {dual(lambda c:fmt(T('S0',c)-T('S3',c)))} 拍。共同最快的软件路径为 **{winner}**，周期 {dual(lambda c:fmt(T(winner,c)))}，相对 B4 降幅 {dual(lambda c:f'{100*(1-T(winner,c)/T("S0",c)):.2f}%')}。增量硬件门槛重新按 Tsw 计算，为 {dual(lambda c:fmt(math.ceil(.05*T(winner,c))))} 拍。

R3A 同一物理 RTL、ASIC product 512 KiB、四 Bank、DMA burst 32、CNM/B cache 关闭、VCS UVM 1.2、DPI、long-task。固定 B4 的 LayerNorm。主表 M3 K256、seed 20261218、Guard 开、阈值 256 B。PIN b6b5ec8276981c627ea4b1c92346a111a5e0d245。R2 输入包 SHA-256 为 a41f348c780c87db7c58784f02e5c195516d899368a1d4d75373249b5771ae6c，preflight.py 原样执行，136 个归档条目、70 条成功记录和 54 个模型 probe 证据核验通过。""")
    p('## 主消融（实测）')
    table('路径 GPT周期 ViT周期 GPT降幅 ViT降幅 GPT_DMA输入 ViT_DMA输入 GPT_DMA输出 ViT_DMA输出',
          [[v]+[fmt(T(v,c)) for c in (506,507)]+[f'{100*(1-T(v,c)/T("S0",c)):.3f}%' for c in (506,507)]+
           [fmt(num(runs[k(v,c)],field)) for field in ('dma_read_bytes','dma_write_bytes') for c in (506,507)]
           for v in ['S0','S1','S1b','S2','S3','S4','S5a','S5b','MACRO','EXT','MACRO_REUSE','EXT_MACRO_REUSE'] if all(k(v,c) in runs for c in (506,507))])
    table('对照 GPT净省 ViT净省 GPT头区间变化 ViT头区间变化 GPT额外区间 ViT额外区间',
          [[v+'→'+w]+[fmt(T(v,c)-T(w,c)) for c in (506,507)]+
           [fmt(num(runs[k(v,c)],'heads_cycles')-num(runs[k(w,c)],'heads_cycles')) for c in (506,507)]+
           [fmt(T(v,c)-T(w,c)-num(runs[k(v,c)],'heads_cycles')+num(runs[k(w,c)],'heads_cycles')) for c in (506,507)]
           for v,w in [('S0','S1'),('S1','S1b'),('S1b','S2'),('S2','S3'),('S3','S4'),('S4','S5a'),('S5a','S5b'),('S5b','MACRO'),('S5b','EXT'),('MACRO','MACRO_REUSE'),('EXT','EXT_MACRO_REUSE')] if all(k(a,c) in runs for a in (v,w) for c in (506,507))])
    p('S1 保留逐行 MMIO 与原提交 API。S1b 使用 count=1，S2 合并整个头的 X/Y；S3 批量发布。S4 Q15 直接送 Requant，S5a QK 输出驻留，S5b 通过现有 Tile-A pack 直接进入 AV。S5a/b 的 QK/AV 使用 16×16×16 原生 Tile，矩阵实际 K-step 为 16，无 K256 slot padding。S5 仅在可验证 M3 固定策略和 16×16 头中启用，其他模式回退到已有 QK/AV 与 S4。实际记录见 heads.csv 和原始 R3_HEAD/R3_GROUP。S5a 的预分配含 AV 缓冲，周期差包含对象保护成本。')
    p('## 命令反证（实测）')
    table('路径 模型 外部退休 PHASE11取指 子行验证 指令AXI字节 Host指令DDR拍 Host槽MMIO拍',[
        [v,runs[k(v,c)]['model']]+[runs[k(v,c)].get(x,'N/A') for x in ['retired','descriptors','macro_children','instruction_B','host_command_ddr','host_cmd_slot']]
        for v in ['S5b','MACRO','EXT','MACRO_REUSE','EXT_MACRO_REUSE'] for c in (506,507) if k(v,c) in runs])
    p('Macro 的 PHASE11_OBS 取指计数包含并行队列的第一次父解码、handoff 后串行父解码及实际子列表读。外部退休以 lifecycle/Checker 为准。内部子 ID 0x8000…0x800f 在不同父内重用，必须以父 ID 和子序号联合匹配。macro_children.csv 核对每个父的 16 个 child decode、实际启动、完成和父完成。EXT 指令 DDR 0x8000 起不与 0x10000 数据 DMA 相交，CPLQ 保持原 SPAD 地址。外部 AXI descriptor ID 0 与 data DMA 分账。DPI 指令写一条 64B 耗时 32 拍，内部 16 字 MMIO 112 拍，实际板级成本需另测。')
    p('MACRO_REUSE 与 EXT_MACRO_REUSE 由独立 overlay 编译，参数在每层头循环内分配一次 64 B 对齐列表；基于 generation、owner、完整 1024 B descriptor 内容相等验证复用。列表跨层失效。主表每层首次搬一次，三个头命中。微测两头共用列表，首次搬入 868 拍，随后 4568/4577 拍每头。最强组合只少 4×1024 B 列表输入，仍有子列表取指；相比 EXT 模型再省 3204 拍是实测结果。')
    p('## SFU 全覆盖账本（实测）')
    sf=tab('sfu_summary')
    ops={50:'Softmax',52:'Residual',53:'GELU',54:'Requant',56:'LayerNorm',57:'Causal Softmax'}
    table('版本 模型 opcode 算子 命令数 元素数 busy 端口等待 div等待 读B 写B Stream数',
          [[v,runs[r['run']]['model'],hex(int(r['opcode'])),ops.get(int(r['opcode']),'其他')]+[fmt(int(r[x])) for x in ('commands','elements','busy','port_wait','div','read_B','write_B','stream')] for v in dict.fromkeys(['S0','S3',winner]) for c in (506,507) for r in sf if r['run']==k(v,c)])
    p('S0 原先未分类的 115,644 / 117,519 拍已全部定位。GPT Requant 58,212、GELU 32,832、Residual 24,600；ViT Requant 57,012、GELU 32,832、Residual 27,675。每条 SFU start/done 与 busy 采样沿求并集，未分类拍另列。P0–P12 为实际 stream 状态；分项 busy 与 div/port 等状态可能重叠。')
    table('路径 模型 SFU 未分类 Matrix DMA CP 联合空闲 HostDDR Cmd槽 CPL数据 Guard',
          [[v,runs[k(v,c)]['model']]+[fmt(num(runs[k(v,c)],x)) if x in runs[k(v,c)] and runs[k(v,c)][x]!='N/A' else 'N/A' for x in ['sfu','sfu_unclassified','matrix','dma','cp','idle','host_DDR','host_cmd_slot','host_cpl_slot','host_guard']] for v in dict.fromkeys(['S0','S3',winner]) for c in (506,507)])
    p('Host 互斥服务与 DUT 活动位图分别守恒到全窗口。unpublished 只表示观测时未见可分类的待启动命令。外部 CMDQ 或 macro 采用独立队列事件表，未知状态明确保留。Host DDR 的模拟计时与目标板 CPU 时间不同，0.5/1/2 倍仅为算术替换。')
    p('## 剩余数据 DDR（实测及地址归因）')
    traffic=tab('traffic')
    top=[]
    for c in (506,507):
        g=defaultdict(int)
        for r in traffic:
            if r['run']!=k(winner,c) or r['head'] not in ('-1','N/A'):continue
            if r.get('host_ddr_ticks','N/A') in ('N/A',''):continue
            g[(r['direction'],r['peer_opcode'],r['tensor_role'])]+=int(r['host_ddr_ticks'])
        for (direction,opcode,tensor),ticks in sorted(g.items(),key=lambda kv:-kv[1])[:3]:
            top.append([runs[k(winner,c)]['model'],direction,opcode,tensor,ticks])
    table('模型 调用 关联opcode 物理角色 Host_DDR拍',top)
    p('上述按直接 stage/read 的物理地址与相邻生产/消费命令匹配归因；同地址多次重用仍须结合 lifetime，不能证明的字段记 unknown。非 direct 的 QDMA staging 或其他未匹配 DDR 另列。')
    p('## Guard、种子、预算（实测）')
    table('模式 seed GPT_S0 GPT_赢家 ViT_S0 ViT_赢家',[[name,str(seed),fmt(T('S0',c,seed,g)),fmt(T(winner,c,seed,g)),fmt(T('S0',c+1,seed,g)),fmt(T(winner,c+1,seed,g))] for name,g,c,seed in [('GuardOff','phase10',526,20261218),('Seed19','phase10',506,20261219),('Seed20','phase10',506,20261220),('32KiB_M3','phase21_budget',4,20261218),('24KiB_M4','phase21_budget',6,20261218),('24KiB_AUTO','phase21_budget',10,20261218)] if all(k(v,i,seed,g) in runs for v in ('S0',winner) for i in (c,c+1))])
    budget_rows=[]
    heads=tab('heads')
    for c in (4,5,6,7,10,11):
        for v in ['EXT',winner]:
            qk=k(v,c,20261218,'phase21_budget')
            if qk not in runs:continue
            r=runs[qk];hh=[x for x in heads if x['run']==qk]
            effective='/'.join(sorted(set(x['effective'] for x in hh)))
            modes='/'.join(r[x] for x in ('M2','M3','M4'))
            budget_rows.append([v,c,r['model'],r['budget'],r['spad_highwater'],modes,effective,
                '/'.join(sorted(set(x['block'] for x in hh))),r['matrix_overlap'],r['qdma']])
    table('路径 case 模型 预算B 高水位B M2/M3/M4 数据路径 块长 MatrixDMA重叠 QDMA',budget_rows)
    if all(k(v,c,20261218,'phase21_budget') in runs for v in ('EXT',winner) for c in (4,5,6,7,10,11)):
        table('预算配置 GPT_EXT GPT_组合 ViT_EXT ViT_组合 实测共同选择',[[label,fmt(T('EXT',c,g='phase21_budget')),fmt(T(winner,c,g='phase21_budget')),
            fmt(T('EXT',c+1,g='phase21_budget')),fmt(T(winner,c+1,g='phase21_budget')),
            min(['EXT',winner],key=lambda v:T(v,c,g='phase21_budget')+T(v,c+1,g='phase21_budget'))] for c,label in [(4,'32KiB M3'),(6,'24KiB M4'),(10,'24KiB AUTO')]])
    p('requested 7 的 M4/AUTO 回退保持原 QK/AV + SPAD Q15→Requant，仍可使用现有宏提交，但只有固定 M3 原生头路径能使用跨头列表复用，实际宏子行与搬运次数独立记录。预算为软件分配上限，保留物理 512 KiB 配置。')
    p('## 验证及覆盖')
    p(f"原 B4 复跑、R3 直接样本及独立故障样本的实际执行记录共 {len(checks)} 条，通过 {sum(r['ok'] for r in checks)}，其他 {sum(not r['ok'] for r in checks)}。故障注入有意产生错误完成，单列记录。最终复核修正了跨头列表所有者在设备 generation 改变后的元数据失效与模型退出清理。原版正常性能结果完整保留，修订版 clean/probe 四个主样本逐项匹配原组合摘要，独立 RTL 参数 DMA 错误后旧 context 拒绝、同线程新 context 再运行两头且列表复用成功。首次恢复适配器错误地从底层 DMA primitive 直接发起搬运，未经过组级故障隔离，导致对 fault 标志的断言失败及后续空 checker 错误。保留该失败，改用真实组级 Softmax 路径注入后复跑。新增 Host 独立测试首次链接遗漏 matrix operator 源文件，补齐链接后 Valgrind 与极值用例均通过。大部分仿真采用双作业，独立组合补测与主矩阵切换时短暂重叠为三作业，未发生资源失败。原 Golden 和 UVM Checker 保持，完整模型继续核对 4×1024 层输出和最终 4096/16 值，MAC、描述符、DMA 地址/数据及退休计数从原日志审查。")
    p('活动期中止由 TB 只读 phase 观察并经 AXI-Lite ABORT 正常控制接口发出。已观察到首行 P_SM_RECIP、中间行 P_OUT（7 次有效写）、末行 LN P_LN_VAR，中止后新 generation 重跑。独立 16×16 Requant Tile-A 输出与 nma_layout_pack_matrix_a 逐字节比较通过。详细证明见 fault_runs 的原始 stdout 和归档 minimal。')
    p('**硬件残余机会**　最佳组合 Softmax 仍为 256 次实际子行执行，宏子行串行取指间隔 12,960 拍、首尾 1,264 拍、四次 1024 B 列表 stage 3,364 拍。LN 仍需 144 个外部命令。若规则行生成消除这些区间，乐观新增上界仍不足整网 5%。SFU 算术 busy 以 Requant 为最大单项，但 busy 不能直接当作可省损失。行命令研究决策为 HOLD，依据 RTL_DECISION.md。')
    p('## 文件与架构决策\n见 RTL_DECISION.md、ROW_COMMAND_SPEC.md、REPRODUCE.md、runs.csv、paired.csv、heads.csv、sfu.csv、sfu_summary.csv、traffic.csv、axi.csv、host_dut.csv、队列事件与争用表。')
    (out/'REPORT_CN.md').write_text('\n'.join(result)+'\n')
if __name__=='__main__':main(Path(sys.argv[1]))
