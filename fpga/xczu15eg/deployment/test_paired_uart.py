"""Synthetic UART fixtures only; no physical measurements."""
import unittest
from paired_uart import parse, WORKLOADS, MACS
from speedup import analyze, MODES, MODELS, KERNELS

NONCE='aabbccdd'
BUILD='a'*40
MANIFEST=dict(sw_git_commit=BUILD,actual_pl_hz=99999001,timer_hz=33333000,cpu_hz=1333320068,gcc_version='13.4.0',profile='zu15eg_bringup_128k')
GOLDEN={w:f'{i:08x}' for i,w in enumerate(WORKLOADS)}


def fixture():
    lines=[f'RC_PAIR_INFO nonce={NONCE} build={BUILD} seed=20261218 pl_hz=99999001 timer_hz=33333000 cpu_hz=1333320068 cache=warm gcc=13.4.0']
    for w in WORKLOADS:
        for m in MODES: lines.append(f'RC_PAIR_VALIDATE {w} {m} {GOLDEN[w]} PASS')
        for run in range(36):
            for slot in range(3):
                mode=MODES[(run+slot)%3]
                phase=0 if run==0 else 1 if run<=5 else 2
                pair=run if run<=5 else run-5
                ticks={'CPU':100,'M0':300,'M3':150}[mode]
                matrix,mac=(0,0) if mode=='CPU' else (50,40)
                dma=64 if mode=='M3' else 0
                issued=MACS[w]+(3072 if w=='TinyViT' and mode!='CPU' else 0)
                lines.append(f'RC_SAMPLE {NONCE} {w} {mode} {phase} {pair} {ticks} {matrix} {mac} {dma} {dma} {MACS[w]} {issued} 0 {GOLDEN[w]} PASS')
    return lines


class PairedTest(unittest.TestCase):
    def validate(self, lines):
        return parse(lines,NONCE,MANIFEST,GOLDEN,domain='SYNTHETIC')

    def test_complete(self):
        rows=self.validate(fixture())
        self.assertEqual(len(rows),540)
        result=analyze([r for r in rows if r['phase']==2 and r['model'] in MODELS])
        self.assertEqual(result['domain'],'SYNTHETIC')
        self.assertAlmostEqual(result['models']['TinyGPT2']['CPU_over_M3'],2/3)
        kernels=analyze([r for r in rows if r['phase']==2 and r['model'] in KERNELS],KERNELS)
        self.assertEqual(len(kernels['models']),3)

    def test_missing_or_duplicate(self):
        good=fixture()
        for bad in (good[:-1],good+[good[-1]],good[:2]+good[3:]):
            with self.assertRaises(ValueError): self.validate(bad)

    def test_bad_metadata(self):
        for source,target in ((BUILD,'b'*40),('timer_hz=33333000','timer_hz=0'),('cpu_hz=1333320068','cpu_hz=1'),(NONCE,'12345678')):
            bad=fixture();bad[0]=bad[0].replace(source,target)
            with self.assertRaises(ValueError): self.validate(bad)

    def test_bad_sample(self):
        good=fixture();idx=next(i for i,line in enumerate(good) if line.startswith('RC_SAMPLE') and ' M3 ' in line)
        for field,value in ((1,'12345678'),(6,'0'),(7,'10000000'),(8,'1000'),(9,'0'),(11,'0'),(12,'0'),(13,'1'),(14,'deadbeef'),(15,'FAIL')):
            bad=good.copy();parts=bad[idx].split();parts[field]=value;bad[idx]=' '.join(parts)
            with self.assertRaises(ValueError): self.validate(bad)

if __name__=='__main__': unittest.main()
