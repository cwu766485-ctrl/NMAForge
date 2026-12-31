"""Synthetic parser unit tests only. Temporary files never enter board results."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


class TestCapture(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name)
        self.run = dict(domain='Actual FPGA Measurement', nonce='deadbeef', experiment='phase13',
                        reference_profile='zu15eg_bringup_128k', timer_hz=33333000, pl_hz=74999252,
                        elf_sha256='0'*64, xsa_sha256='0b23e4fd6bd2aaf1091832d15a4d2c1dbef913641303e4fa46d223546707e3de')
        build = dict(experiment='phase13', stages={'nma_v111_full_demo':'PASS'},
                     elf_sha256=self.run['elf_sha256'], xsa_sha256=self.run['xsa_sha256'],
                     fixture_sha256='e03a2cbe9a26fa2313ae66071910fd39c3e335241acc65231f86d16866e87a4d')
        data = json.dumps(build).encode()
        (self.path/'build_status.json').write_bytes(data)
        self.run['build_status_sha256'] = hashlib.sha256(data).hexdigest()
        (self.path/'jtag.log').write_text('RC_JTAG_PASS nonce=deadbeef\n')
        self.lines = ['RC_BEGIN stage=8 nonce=deadbeef',
                      'RC_PROBE version=1000000a spad=131072 cnm=0 timer_hz=33333000 pl_config_hz=74999252',
                      'INFER_INFO nonce=deadbeef seed=20261218 timer_hz=33333000 pl_hz=74999252 warmups=5 repeats=30']
        modes = 'A53_REF A53_NEON M3 M3_DIRECT LN LN_SM FFN ATTENTION PREPACK'.split()
        for model in ('TinyGPT2','TinyViT'):
            self.lines.append(f'PREPACK_TICKS deadbeef {model} 42')
            for i, mode in enumerate(modes):
                self.lines.append(f'INFER_LAYER {model} {mode} direct={57 if i>=3 else 0} PASS')
            for r in range(1,31):
                for i, mode in enumerate(modes):
                    counters = '0 0 0 0' if i<2 else '20 10 4 4'
                    self.lines.append(f'INFER_SAMPLE deadbeef {model} {mode} {r} {100*(i+1)} {counters} {57 if i>=3 else 0} PASS')
        self.lines.append('RC_END stage=8 nonce=deadbeef result=0')

    def parse(self, lines):
        (self.path/'run.json').write_text(json.dumps(self.run))
        (self.path/'uart.log').write_text('\n'.join(lines))
        return subprocess.run([sys.executable, Path(__file__).with_name('summarize_inference.py'), self.path],
                              capture_output=True, timeout=10)

    def test_complete(self):
        result = self.parse(self.lines)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads((self.path/'inference_summary.json').read_text())
        for model in ('TinyGPT2','TinyViT'):
            self.assertEqual(report[model]['prepack_setup_ticks'], 42)
            self.assertAlmostEqual(report[model]['modes']['PREPACK']['neon_over_mode'], 2/9)
            self.assertAlmostEqual(report[model]['modes']['PREPACK']['direct_over_mode'], 4/9)
        self.assertEqual(len((self.path/'inference_samples.csv').read_text().splitlines()), 541)

    def test_reject_bad_evidence(self):
        for change in (self.lines[:3]+self.lines[4:], self.lines[:-2]+self.lines[-1:],
                       self.lines[:-1]+self.lines[-2:], self.lines[:-1]+['MODEL_MISMATCH',self.lines[-1]]):
            self.assertNotEqual(self.parse(change).returncode, 0)
        for old, new in [('deadbeef TinyGPT2', '00000000 TinyGPT2'), ('direct=57','direct=1'),
                         ('20 10 4 4','20 30 4 4'), ('spad=131072','spad=524288')]:
            self.assertNotEqual(self.parse([line.replace(old,new) for line in self.lines]).returncode, 0)
        for key, value in [('pl_hz',100000000), ('build_status_sha256','0'*64), ('experiment','legacy')]:
            saved = self.run[key]
            self.run[key] = value
            self.assertNotEqual(self.parse(self.lines).returncode, 0)
            self.run[key] = saved
        self.assertFalse((self.path/'inference_summary.json').exists())


if __name__ == '__main__':
    unittest.main()
