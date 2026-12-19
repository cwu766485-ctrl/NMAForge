#!/usr/bin/env python3
"""Check actual XSA hardware handoff without extracting vendor PS settings."""
import argparse
import json
import hashlib
from pathlib import Path
import xml.etree.ElementTree as ET
import zipfile


def inspect(path, profile, nominal_mhz, ila=True):
    with zipfile.ZipFile(path) as z:
        top=[n for n in z.namelist() if n.endswith('.hwh') and '/' not in n and not n.startswith('cimforge_system_')]
        if len(top)!=1: raise ValueError('Expected single top HWH')
        root=ET.fromstring(z.read(top[0]))
        modules={m.get('INSTANCE'):m for m in root.findall('.//MODULE')}
        def bus(mod,name):
            item=modules[mod].find(f'./BUSINTERFACES/BUSINTERFACE[@NAME="{name}"]')
            if item is None: raise ValueError(f'Missing interface {mod}/{name}')
            return dict(item.attrib),{x.get('NAME'):x.get('VALUE') for x in item.findall('.//PARAMETER')}
        def net(mod,name): return modules[mod].find(f'./PORTS/PORT[@NAME="{name}"]').get('SIGNAME')
        p=profile['parameters']; observed={x.get('NAME'):x.get('VALUE') for x in modules['accel_0'].findall('./PARAMETERS/PARAMETER')}
        for key in ('SPAD_WORDS_PER_BANK','ENABLE_CNM','ENABLE_MATRIX_B_CACHE','DMA_MAX_BURST_BEATS'):
            if int(observed[key])!=p[key]: raise ValueError(f'Elaborated parameter mismatch: {key}')
        a,ap=bus('accel_0','M_AXI');s,sp=bus('accel_0','S_AXI');ps,pp=bus('ps8','S_AXI_HP0_FPD');hpm,hp=bus('ps8','M_AXI_HPM0_FPD');si,_=bus('data_smc','S00_AXI');mi,_=bus('data_smc','M00_AXI');ci,_=bus('ctrl_ic','S00_AXI');co,_=bus('ctrl_ic','M00_AXI')
        if (a['BUSNAME'],mi['BUSNAME'],hpm['BUSNAME'],co['BUSNAME'])!=(si['BUSNAME'],ps['BUSNAME'],ci['BUSNAME'],s['BUSNAME']): raise ValueError('AXI topology mismatch')
        if ap['DATA_WIDTH']!='128' or ap['ADDR_WIDTH']!='64' or ap['PROTOCOL']!='AXI4' or int(ap['MAX_BURST_LENGTH'])<p['DMA_MAX_BURST_BEATS'] or pp['DATA_WIDTH']!='128' or sp['DATA_WIDTH']!='32' or sp['PROTOCOL']!='AXI4LITE': raise ValueError('AXI metadata mismatch')
        clock=int(ap['FREQ_HZ'])
        if abs(clock-nominal_mhz*1000000)>nominal_mhz*1000: raise ValueError('PL clock mismatch')
        if len({net('accel_0','aclk'),net('ps8','pl_clk0'),net('rst_pl','slowest_sync_clk')})!=1 or net('accel_0','aresetn')!=net('rst_pl','peripheral_aresetn') or net('ps8','pl_resetn0')!=net('rst_pl','ext_reset_in'): raise ValueError('Clock/reset mismatch')
        if net('accel_0','irq')!=net('irq_concat','In0') or net('irq_concat','dout')!=net('ps8','pl_ps_irq0'): raise ValueError('IRQ mismatch')
        if ila and (bus('system_ila_ctrl','SLOT_0_AXI')[0]['BUSNAME']!=s['BUSNAME'] or bus('system_ila_ctrl','SLOT_1_AXI')[0]['BUSNAME']!=a['BUSNAME'] or net('system_ila_ctrl','probe0')!=net('accel_0','irq') or net('system_ila_ctrl','probe1')!=net('accel_0','aresetn')): raise ValueError('ILA connectivity mismatch')
        ranges=[x.attrib for x in root.findall('.//MEMRANGE') if x.get('INSTANCE')=='accel_0']
        if len(ranges)!=1 or int(ranges[0]['BASEVALUE'],16)!=profile['fpga']['mmio_base'] or int(ranges[0]['HIGHVALUE'],16)-int(ranges[0]['BASEVALUE'],16)!=0xfffff: raise ValueError('MMIO aperture mismatch')
        bits=[n for n in z.namelist() if n.endswith('.bit')]
        psu=[n for n in z.namelist() if n.endswith('psu_init.tcl')]
        return dict(status='PASS',profile=profile['profile'],actual_pl_hz=clock,nominal_pl_mhz=nominal_mhz,actual_parameters={k:int(observed[k]) for k in p},dma_width=int(ap['DATA_WIDTH']),dma_addr_width=int(ap['ADDR_WIDTH']),hp0_addr_width=int(pp['ADDR_WIDTH']),dma_max_burst=int(ap['MAX_BURST_LENGTH']),mmio_base=int(ranges[0]['BASEVALUE'],16),mmio_range=0x100000,ila=ila,irq='PL_IRQ0',bitstream_in_xsa=len(bits)==1,bit_sha256=hashlib.sha256(z.read(bits[0])).hexdigest() if len(bits)==1 else None,psu_init_sha256=hashlib.sha256(z.read(psu[0])).hexdigest() if len(psu)==1 else None)

if __name__=='__main__':
    p=argparse.ArgumentParser();p.add_argument('--xsa',type=Path,required=True);p.add_argument('--profile',type=Path,required=True);p.add_argument('--freq',type=int,default=100);p.add_argument('--no-ila',action='store_true');a=p.parse_args();print(json.dumps(inspect(a.xsa,json.loads(a.profile.read_text()),a.freq,not a.no_ila),indent=2))
