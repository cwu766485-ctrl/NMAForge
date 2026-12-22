from pathlib import Path
import csv,json,sys,math
from run_r3 import names
from replay_model import run
def main(out):
    run(out)
    winner=names[json.loads((out/'winner.json').read_text())]
    rows=list(csv.DictReader((out/'replay.csv').open()))
    chosen=[r for r in rows if r['kind']=='conditional_row_command' and r['row_switch']=='2' and r['parent_cost']=='16']
    assert len(chosen)==2
    # The committed gate needs a validated conservative >=5% gain, and
    # even the generous no-parent-cost opportunity is lower here.
    assert all(int(x['upper'])<int(x['threshold']) for x in chosen), 'Hardware gate requires further assessment'
    lines=['# Round 3 RTL 架构立项决策','',
        f'**HOLD。** 共用最强软件对照为 {winner}。在该路径上，按实际命令写、已暴露组末完成、行间隔及端口阻塞得到的条件上界均小于整网 5% 门槛。保留产品 RTL 和算术路径。','',
        '|模型|Tsw|5%最低节省|槽写|全部组末消费|LN行间隔|端口等待|Macro子间隔|Macro首尾|列表搬入|乐观上界|2拍切换/16拍父开销估算|扣校准误差|',
        '|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|']
    for r in chosen:
        r['macro_edges']=str(int(r['macro_start'])+int(r['macro_finish']))
        lines.append('|'+ '|'.join(r[k] for k in ['model','Tsw','threshold','exclusive_slot','tail_all','gap','ports','macro_gap','macro_edges','macro_list','upper','conditional','discounted'])+'|')
    lines.extend(['','上界是条件估算，故意删除全部组末完成消费和行间隔、全部端口等待且不计父自身代价。各组实际首行发布前的 descriptor slot 写、算术区间内的端口拒绝、done 后间隔、末行 done 到最后 consume 是不同区间。仍有一次父发布、取指、完成和轮询，真实可达收益应降低。每组行流水现有 next launch 已很短，外部取指和算术有重叠，不能再把所有取指拍追加到这个上界。对 macro 软件基线，Softmax 已有父完成，仍把所有子间隔、父首次解码至首子启动、末子到父完成发起以及四次列表 stage 区间计作乐观可消，避免漏掉规则行生成取代列表的机会。这些窗口互不重叠。没有证据证明能越过门槛。','',
        '整数回放：同一组 setup + 各行 launch→done + 顺序行间隔 + 尾部 consume，原始序列逐事件恢复。用 GPT S2/S3 拟合每个额外完成的服务代价，在 ViT S2/S3 和 R2 B3/B4 LN 独立形状验证。保留实际端口阻塞和依赖，因此对未实现的行控制器只能提供机会估算。replay.csv 扫描 1/2/4/8 拍行切换与 8/16/32/64 拍父启动，校准误差从候选节约中扣除。','',
        '没有经过最佳软件配置的独立 ≥10% 硬件增益实测，故不启动单形状硬件性能原型。建议下轮先按实际剩余数据 DDR 访问与算子级 SFU 证据评审更大的数据流优化机会。具体候选行命令 ABI、状态机、错误归属和验证计划见 ROW_COMMAND_SPEC.md。ISSCC 2027 2.4 与 8.9 提供研究启发，未声称复现论文。'])
    (out/'RTL_DECISION.md').write_text('\n'.join(lines)+'\n')
if __name__=='__main__':main(Path(sys.argv[1]))
