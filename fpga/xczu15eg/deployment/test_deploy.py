#!/usr/bin/env python3
"""Synthetic control-plane fixtures only. No hardware artifacts or real JTAG."""
import tempfile
from pathlib import Path
import unittest
import deploy

class Rehearsal(unittest.TestCase):
    def setUp(self):
        self.profile=dict(profile='zu15eg_bringup',spad_bytes=524288,cnm=0,matrix_b_cache=0,dma_burst=32,pl_freq_mhz=100,part='xczu15eg-ffvb1156-2-i',mmio_base=0xa0000000,hw_version=0x1000000a,ila=1)
        self.good='RC_BEGIN stage=7 nonce=aabbccdd\nRC_MODEL TinyGPT2 M3 PASS\nRC_BENCH TinyGPT2 M3 100 20 10 4 4\nRC_MODEL TinyViT M3 PASS\nRC_BENCH TinyViT M3 100 20 10 4 4\nRC_END stage=7 nonce=aabbccdd result=0\n'
    def test_valid_profile(self): deploy.verify_profile(self.profile,'zu15eg_bringup',524288,100)
    def test_explicit_75mhz_fallback(self):
        profile = dict(self.profile, pl_freq_mhz=75)
        deploy.verify_profile(profile, 'zu15eg_bringup', 524288, 75)
        with self.assertRaisesRegex(deploy.DeploymentError, 'frequency'):
            deploy.verify_profile(profile, 'zu15eg_bringup', 524288, 100)
    def test_wrong_profile(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'profile'): deploy.verify_profile(self.profile,'fpga_optimized',None,100)
    def test_explicit_no_ila_profile(self):
        profile = dict(self.profile, profile='zu15eg_bringup_128k_no_ila', spad_bytes=131072, ila=0)
        deploy.verify_profile(profile, profile['profile'], 131072, 100)
        self.assertNotIn('hw/cimforge_board.ltx', deploy.hardware_artifacts(0))
        self.assertIn('hw/cimforge_board.ltx', deploy.hardware_artifacts(1))
        with self.assertRaisesRegex(deploy.DeploymentError, 'ILA'):
            deploy.verify_profile(dict(profile, ila=1), profile['profile'], 131072, 100)
    def test_wrong_spad(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'SPAD'): deploy.verify_profile(self.profile,'zu15eg_bringup',131072,100)
    def test_wrong_frequency(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'frequency'): deploy.verify_profile(self.profile,'zu15eg_bringup',None,200)
    def test_missing_file(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaisesRegex(deploy.DeploymentError,'missing'): deploy.verify_files(Path(d),{},['fixture.dat'])
    def test_wrong_hash(self):
        with tempfile.TemporaryDirectory() as d:
            p=Path(d)/'fixture.dat';p.write_text('offline fixture')
            with self.assertRaisesRegex(deploy.DeploymentError,'hash'): deploy.verify_files(Path(d),{'fixture.dat':'bad'},['fixture.dat'])
            deploy.verify_files(Path(d),{'fixture.dat':deploy.digest(p)},['fixture.dat'])
    def test_uart_timeout(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'UART'): deploy.validate_uart('',7,'aabbccdd','M3')
    def test_jtag_failure(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'JTAG'): deploy.validate_jtag(1,'RC_JTAG_PASS nonce=aabbccdd','aabbccdd')
    def test_old_log(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'stale'): deploy.validate_uart(self.good,7,'88776655','M3')
    def test_duplicate_log(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'stale'): deploy.validate_uart(self.good+self.good,7,'aabbccdd','M3')
    def test_incomplete_model(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'incomplete'): deploy.validate_uart(self.good.replace('RC_MODEL TinyViT M3 PASS',''),7,'aabbccdd','M3')
    def test_golden_mismatch(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'Golden'): deploy.validate_uart(self.good.replace('RC_MODEL TinyViT M3 PASS','RC_CHECK_FAIL line=9'),7,'aabbccdd','M3')
    def test_benchmark_parse(self):
        with self.assertRaisesRegex(deploy.DeploymentError,'benchmark'): deploy.validate_uart(self.good.replace('RC_BENCH TinyViT M3 100 20 10 4 4','RC_BENCH TinyViT M3 broken'),7,'aabbccdd','M3',True)
    def test_success(self):
        deploy.validate_uart(self.good,7,'aabbccdd','M3',True)
        deploy.validate_jtag(0,'RC_JTAG_PASS nonce=aabbccdd','aabbccdd')
    def test_stability(self):
        good='RC_BEGIN stage=7 nonce=aabbccdd\n'+''.join(f'RC_MODEL TinyGPT2 M3 PASS\nRC_MODEL TinyViT M3 PASS\nRC_STABILITY {i} PASS\n' for i in range(1,4))+'RC_END stage=7 nonce=aabbccdd result=0\n'
        deploy.validate_uart(good,7,'aabbccdd','M3',repeats=3)
        with self.assertRaisesRegex(deploy.DeploymentError,'stability'):
            deploy.validate_uart(good.replace('RC_STABILITY 2 PASS',''),7,'aabbccdd','M3',repeats=3)
    def test_unsafe_path(self):
        with tempfile.TemporaryDirectory() as d:
            with self.assertRaisesRegex(deploy.DeploymentError,'unsafe'): deploy.verify_files(Path(d),{'../fixture.dat':'bad'},[])

if __name__=='__main__': unittest.main(verbosity=2)
