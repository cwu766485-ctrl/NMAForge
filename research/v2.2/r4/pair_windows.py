from pathlib import Path
import sys,json,csv,collections
out=Path(sys.argv[1]);ds={p.stem:json.loads(p.read_text()) for p in (out/'derived_r4').glob('*.json')}
pairs=[];layers=[]
def key(base,v,c,ext=False,fuse=False,seed=20261218,gate='phase10'):
    return f'{base}{"F" if fuse else ""}_{v}_{"EXT" if ext else "COMBO"}_probe_{gate}_{c}_{seed}'
def aggregate(d):
    dd=collections.defaultdict(lambda:[0,0])
    for x in d['ln_windows']:
        if x['name']=='nma_ln_rows_requant_i8':dd[x['layer']][0]+=x['cycles']
    for x in d['gemms']:
        if x['gelu'] or x['fused']:dd[x['layer']][1]+=x['cycles']
    return dd
def pair(a,b,label):
    if a not in ds or b not in ds:return
    d,e=ds[a],ds[b];x,y=d['runs'][0],e['runs'][0]
    aa,bb=aggregate(d),aggregate(e)
    ln=ffn=0
    for layer in sorted(set(aa)|set(bb)):
        la,fa=aa[layer];lb,fb=bb[layer]
        l=la-lb;f=fa-fb;ln+=l;ffn+=f
        layers.append(dict(control=a,run=b,label=label,layer=layer,ln_before=la,ln_after=lb,ln_saved=l,
                           ffn_before=fa,ffn_after=fb,ffn_saved=f))
    saved=x['total_cycles']-y['total_cycles']
    pairs.append(dict(control=a,run=b,label=label,before=x['total_cycles'],after=y['total_cycles'],saved=saved,
      pct=saved*100/x['total_cycles'],ln_saved=ln,ffn_saved=ffn,other_saved=saved-ln-ffn,
      dma_in_saved=x['dma_read_bytes']-y['dma_read_bytes'],dma_out_saved=x['dma_write_bytes']-y['dma_write_bytes'],
      sfu_saved=x['sfu']-y['sfu'],idle_saved=x['idle']-y['idle'],desc_saved=x['retired']-y['retired']))
for c in (506,507):
    for a,b in ((0,1),(0,2),(1,3),(2,3),(1,4),(4,5),(3,5)):
        pair(key('A',a,c),key('A',b,c),f'A{a}->A{b}')
    pair(key('A',5,c),key('D',6,c),'A5->A6')
    pair(key('A',5,c),key('E',8,c),'A5->A8')
    pair(key('E',8,c),key('D',6,c),'A8->A6')
    pair(key('D',6,c),key('D',7,c),'A6->A7')
    pair(key('A',0,c),key('D',6,c),'A0->A*')
    pair(key('D',6,c),key('Hoff',6,c),'H0->Hoff')
    pair(key('D',6,c),key('H',6,c),'H0->Hbypass')
    pair(key('D',6,c),key('H',6,c,fuse=True),'A*->H1')
    pair(key('A',0,c),key('H',6,c,fuse=True),'A0->H1')
for c in (4,5,6,7,10,11):
    for ext in (False,True):
        pair(key('A',0,c,ext,gate='phase21_budget'),key('D',6,c,ext,gate='phase21_budget'),'budget A0->A*')
        pair(key('D',6,c,ext,gate='phase21_budget'),key('H',6,c,ext,True,gate='phase21_budget'),'budget A*->H1')
for name,rows in [('paired.csv',pairs),('layer_windows.csv',layers)]:
    with (out/name).open('w',newline='') as f:
        w=csv.DictWriter(f,fieldnames=list(rows[0]));w.writeheader();w.writerows(rows)
