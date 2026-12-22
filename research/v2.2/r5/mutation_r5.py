from audit_r5 import *
out=Path(os.environ['OUT'])
# Actual final R5 X sample. Use the same validators as report generation.
p=next(out.glob('runs_r5/R56_R5V3F_6_COMBO_probe_phase10_506_20261218/try*/probe.trace'))
ll,dd,gg=trace(p)
x=next(x for x in ll if x[2]==48 and x[4]==64);t=x[0];end=next(v for v in dd[3] if v>=t);dst=x[-1]
words=word_addresses(gg,t,end,0,2**32);expected=list(range(dst,dst+4096,4))
exact_words(words,expected)
r=next(x for x in ll if x[2]==52)
rt=r[0];re=next(v for v in dd[4] if v>=rt)
rec=dict(a=r[-4],b=r[-3],c=r[-1])
reads=read_words(gg,rt,re);writes=word_addresses(gg,rt,re,0,2**32)
log=(p.parent/'stdout.log').read_text()
shift=next(x['shift'] for x in items(log,'R5_DUT_LAUNCH') if x['tick']==rt)
residual_audit(rec,reads,writes,shift,shift)
ln=[dict(a=x[-4]) for x in ll if x[2]==56 and x[0]>re][:16];next_ln_audit(rec,ln)
def reject(name,fn):
    try:fn()
    except AssertionError:print('MUTATION_REJECTED',name);return
    raise AssertionError(name)
bad=words.copy();bad[-1]-=4
reject('wrong_column',lambda:exact_words(bad,expected))
reject('dropped_read',lambda:residual_audit(rec,reads[:-1],writes,shift,shift))
wrong=ln.copy();wrong[0]={'a':rec['a']}
reject('stale_X',lambda:next_ln_audit(rec,wrong))
reject('wrong_shift',lambda:residual_audit(rec,reads,writes,shift,shift^1))
a,z=(o.parse_calls(log)[tag][0][0] for tag in ('start','stop'))
q=load_queue(p,a,z);life=one(log,'CLUSTER_TASK_LIFECYCLE');ck=one(log,'SW_VAL_CHECKER_SUMMARY')
queue_audit(q,life['retired'],ck['launches'],life['epoch'])
i=next(i for i,x in enumerate(q) if x[1]=='C')
reject('missing_completion',lambda:queue_audit(q[:i]+q[i+1:],life['retired'],ck['launches'],life['epoch']))
print('R5_MUTATION_PASS')
