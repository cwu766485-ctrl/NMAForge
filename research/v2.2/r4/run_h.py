from run_r4 import *
out=Path(os.environ['OUT'])
def specs(v,c,base='H',fuse=False,seed=20261218,gate='phase10',build='probe',ext=False):
    return (v,c,seed,gate,build,ext,base,fuse)
w=json.loads((out/'winner_with_bridge.json').read_text())
win={int(c):rows[0] for c,rows in w.items()}
# Main four-way comparison: H0 already measured, Hoff/Hbypass/H1.
main=[]
for b,f in [('Hoff',False),('H',False),('H',True)]:
    main.extend(specs(v,c,b,f,ext=ext) for c,(t,v,ab,ext) in win.items())
stage(out,main)
# Directed legal, error and queue-wrap cases use separate windows.
stage(out,[specs(0,c,"C2",gate="r4_weight") for c in range(3,15)])
stage(out,[specs(0,c,"Hoff",gate="r4_weight_life") for c in (0,1)])
stage(out,[specs(0,0,'Hoff',gate='r4_fusion')])
stage(out,[specs(0,c,'H',gate='r4_fusion') for c in range(9)])
# Primary A0/A* and H1 with clean/observed, additional seeds and Guard disabled.
for c,(t,v,ab,ext) in win.items():
    stage(out,[specs(0,c,'A',build='clean'),specs(v,c,ab,build='clean',ext=ext),specs(v,c,'H',True,build='clean',ext=ext)])
for seed in (20261219,20261220):
    stage(out,[specs(v,c,b,f,seed,ext=e) for c,(_,winner,ab,ext) in win.items()
        for v,b,f,e in ((0,'A',False,False),(winner,ab,False,ext),(winner,'H',True,ext))])
stage(out,[specs(v,c+20,b,f,ext=e) for c,(_,winner,ab,ext) in win.items()
        for v,b,f,e in ((0,'A',False,False),(winner,ab,False,ext),(winner,'H',True,ext))])
# Constrained budget controls: real EXT only vs combo, optimized variants on both,
# compare the same policy and same budget before selecting the fastest.
for c in (4,5,6,7,10,11):
    _,v,ab,ext=win[506+c%2]
    stage(out,[specs(0,c,'A',gate='phase21_budget',ext=True),
        specs(0,c,'A',gate='phase21_budget'),
        specs(v,c,ab,gate='phase21_budget',ext=True),
        specs(v,c,ab,gate='phase21_budget'),
        specs(v,c,'H',True,gate='phase21_budget',ext=True),
        specs(v,c,'H',True,gate='phase21_budget')])
