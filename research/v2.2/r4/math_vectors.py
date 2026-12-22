from pathlib import Path
import subprocess,sys,ctypes,random
out=Path(sys.argv[1]);out.mkdir(exist_ok=True)
subprocess.run(['gcc','-shared','-fPIC','-O2','-Isw/include','sw/golden/nma_golden.c','-o',str(out/'golden.so')],check=True)
g=ctypes.CDLL(str(out/'golden.so'))
r=random.Random(20261220)
xs=list(range(-2048,2049))+[-2**31,2**31-1,-513,-512,-511,511,512,513,2,4]
xs += [r.randrange(-2**31,2**31) for _ in range(10000)]
xs += [0]*((-len(xs))%256)
n=len(xs)
X=(ctypes.c_int32*n)(*xs);Y=(ctypes.c_int32*n)();Q=(ctypes.c_int8*n)()
g.nma_golden_gelu_q8_8(X,Y,n)
def gelu(x):return 0 if x<=-512 else x if x>=512 else x*(x+512)>>10
assert list(Y)==list(map(gelu,xs))
with (out/'vectors.txt').open('w') as f:
 f.write(f'{n//256*32}\n')
 for shift in range(32):
  g.nma_golden_requant_i8(Y,Q,n,shift,1)
  py=[max(-128,min(127,(gelu(x)+(1<<(shift-1) if shift else 0))>>shift)) for x in xs]
  assert list(Q)==py
  for j in range(0,n,256):
   f.write(f'{shift}\n')
   for x,q in zip(xs[j:j+256],py[j:j+256]):f.write(f'{x&0xffffffff:08x} {q&255:02x}\n')
print('C/Python exact',n*32,'GELU then RQ counterexample',[(x,gelu(x),(gelu(x)+2)>>2) for x in [2,4]])
