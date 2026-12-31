"""Vitis Unified 2026.1 build from actual XSA. Run via vitis -s this script.
Explicit environment inputs permit pre-implementation rehearsal and final XSA rebuild.
"""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import struct
import vitis
from inspect_xsa import inspect

repo=Path(__file__).resolve().parents[3]
xsa=Path(os.environ['NMAFORGE_XSA']).resolve(strict=True)
model=Path(os.environ['NMAFORGE_MODEL_DIR']).resolve(strict=True)
out=Path(os.environ['NMAFORGE_SW_BUILD']).resolve();resume=os.environ.get("NMAFORGE_RESUME")=="1";out.mkdir(parents=True,exist_ok=resume)
profile=os.environ.get('NMAFORGE_PROFILE','zu15eg_bringup')
cfg=json.loads((repo/'config/profiles'/f'{profile}.json').read_text());p=cfg['parameters'];f=cfg['fpga']
freq=int(os.environ.get('NMAFORGE_PL_FREQ_MHZ',f['pl_freq_mhz']))
actual_hz=inspect(xsa,cfg,freq,bool(f["enable_ila"]))["actual_pl_hz"]
commit=os.environ.get("NMAFORGE_SW_COMMIT")
if not commit:
    commit=subprocess.check_output(["git","-C",str(repo),"rev-parse","HEAD"],text=True).strip()
if not re.fullmatch(r"[0-9a-f]{40}",commit): raise RuntimeError("Missing full software source commit")
client=vitis.create_client(port=int(os.environ.get("NMAFORGE_VITIS_PORT","54937")));workspace=out/'workspace';client.set_workspace(str(workspace))
names=['01_ps_hello','02_ddr_test','03_nma_probe','04_nma_compute','05_nma_dma','06_nma_irq','07_nma_models','nma_v111_full_demo']


def unique(paths,label):
    paths=list(paths)
    if len(paths)!=1: raise RuntimeError(f'{label}: expected one file, found {paths}')
    return paths[0]


def elf_load_ranges(path):
    data=path.read_bytes();phoff=struct.unpack_from('<Q',data,32)[0];entsize,num=struct.unpack_from('<HH',data,54)
    ranges=[]
    for i in range(num):
        kind,_,_,_,phys,_,mem,_=struct.unpack_from('<IIQQQQQQ',data,phoff+i*entsize)
        if kind==1 and mem:ranges.append((phys,phys+mem))
    return ranges


def configure_linker(path,fsbl,stage,prefer_ocm=True):
    text=path.read_text()
    matches=list(re.finditer(r'(\w*ddr\w*\s*:\s*ORIGIN\s*=\s*)(0x[0-9a-f]+)(\s*,\s*LENGTH\s*=\s*)(0x[0-9a-f]+)',text,re.I))
    match=next((m for m in matches if int(m[2],16)<0x100000000 and int(m[4],16)>=0x2000000),None)
    if not match: raise RuntimeError('XSA-generated low DDR region missing')
    orig=int(match[2],16);end=min(orig+int(match[4],16),0x100000000);start=max(orig,0x100000)
    if end-start<0x2000000: raise RuntimeError('Insufficient DDR region')
    text=text[:match.start()]+f'{match[1]}0x{start:x}{match[3]}0x{end-start:x}'+text[match.end():]
    mode='DDR';heap=0x800000;stack=0x100000
    if stage==1 and prefer_ocm:
        ocm=re.search(r'(\w*ocm\w*)\s*:\s*ORIGIN\s*=\s*(0x[0-9a-f]+)\s*,\s*LENGTH\s*=\s*(0x[0-9a-f]+)',text,re.I)
        if ocm:
            lo=int(ocm[2],16);hi=lo+int(ocm[3],16);cursor=lo;gaps=[]
            for a,b in sorted(elf_load_ranges(fsbl)):
                if a>=hi or b<=lo:continue
                if a>cursor:gaps.append((cursor,a))
                cursor=max(cursor,b)
            if cursor<hi:gaps.append((cursor,hi))
            gaps=[((a+4095)&~4095,b&~4095) for a,b in gaps];gaps=[(a,b) for a,b in gaps if b-a>=0x8000]
            if gaps:
                a,b=max(gaps,key=lambda q:q[1]-q[0]);ddr_name=match[1].split(':')[0].strip()
                text=text[:ocm.start()]+f'{ocm[1]} : ORIGIN = 0x{a:x}, LENGTH = 0x{b-a:x}'+text[ocm.end():]
                text=re.sub(rf'(>\s*){ddr_name}\b',rf'\g<1>{ocm[1]}',text)
                mode='OCM';heap=0x400;stack=0x1000
    for key,size in [('_HEAP_SIZE',heap),('_STACK_SIZE',stack)]:
        text,n=re.subn(rf'({key}\s*=\s*defined\({key}\)\s*\?\s*{key}\s*:\s*)0x[0-9a-f]+',rf'\g<1>0x{size:x}',text,flags=re.I)
        if not n: raise RuntimeError(f'Generated linker missing {key}')
    path.write_text(text);return mode

try:
    if resume:
        staged=workspace/'nma_board'/'hw'/xsa.name
        if not staged.is_file() or hashlib.sha256(staged.read_bytes()).digest()!=hashlib.sha256(xsa.read_bytes()).digest(): raise RuntimeError('Resume XSA mismatch')
        platform=client.get_component(name='nma_board')
    else:
        platform=client.create_platform_component(name='nma_board',hw_design=str(xsa),os='standalone',cpu='psu_cortexa53_0',domain_name='rc_a53',no_boot_bsp=False,compiler='gcc')
        platform.report();platform.build()
    xpfm=client.find_platform_in_repos('nma_board')
    fsbls=list((workspace/'nma_board').rglob('fsbl.elf'))+list((workspace/'nma_board').rglob('zynqmp_fsbl.elf'))
    exported=[x for x in fsbls if 'export' in x.parts]
    pl=unique((workspace/'nma_board'/'hw'/'sdt').glob('pl.dtsi'),'SDT PL description').read_text()
    accel=re.search(r'accel_0:\s*ai_accel_top@a0000000\s*\{([^}]+)\}',pl,re.S)
    irq=re.search(r'interrupts\s*=\s*<\s*0\s+(\d+)\s+4\s*>',accel[1]) if accel else None
    if not irq: raise RuntimeError('Expected generated level-high SPI for accel_0')
    irq_id=int(irq[1])+32
    print('NMA_SDT_IRQ_ID',irq_id,flush=True)
    fsbl=unique(exported or fsbls,'FSBL');shutil.copy2(fsbl,out/'cimforge_fsbl.elf')
    statuses={}
    # Polling/model stages first; a failure in GIC mapping cannot prevent their build.
    for stage in (8,):
        name=names[stage-1]
        try:
            if resume and (workspace/name).exists():
                component=client.get_component(name=name);component.clean()
            else:
                component=client.create_app_component(name=name,platform=xpfm,domain='rc_a53',template='empty_application')
            location=Path(component.component_location);src=location/'src';src.mkdir(exist_ok=True)
            if stage==1:
                shutil.copy2(repo/'sw/baremetal/phase12/nma_rc_hello.c',src/'rc_stage.c')
            else:
                for path in (repo/'sw/include').glob('*.h'): shutil.copy2(path,src/path.name)
                for path in (repo/'sw/hal/xilinx').glob('*.[ch]'): shutil.copy2(path,src/path.name)
                for group in ('driver','golden','runtime','operators','models','benchmark'):
                    for path in (repo/'sw'/group).glob('*.c'): shutil.copy2(path,src/path.name)
                shutil.copy2(repo/'sw/baremetal/phase12/model_image.h',src/'model_image.h');shutil.copy2(model/'model_fixture.h',src/'model_fixture.h')
                (src/'nma_fpga_config.h').write_text(f'#define NMA_FPGA_MMIO_BASE {f["mmio_base"]}u\n#define NMA_FPGA_HW_VERSION {f["hw_version"]}u\n#define NMA_FPGA_SPAD_BYTES_EXPECTED {p["SPAD_WORDS_PER_BANK"]*16}u\n#define NMA_FPGA_CNM {p["ENABLE_CNM"]}u\n#define NMA_FPGA_PL_FREQ_HZ {actual_hz}ULL\n#define NMA_FPGA_IRQ_ID {irq_id}u\n#define NMA_RC_BUILD_ID "{commit}"\n')
                (src/'rc_stage.c').write_text(f'#define RC_STAGE {stage}\n'+(repo/'sw/baremetal/phase12/nma_rc_app.c').read_text())
            linker=unique(location.rglob('lscript.ld'),'generated linker');original_linker=linker.read_text();memory=configure_linker(linker,fsbl,stage)
            component.set_app_config(key='USER_COMPILE_OPTIMIZATION_LEVEL',values='-O2')
            component.set_app_config(key='USER_LINK_OTHER_FLAGS',values=f'-Wl,-Map={location.as_posix()}/rc_link.map')
            try:
                component.build()
                if not list(location.rglob(f'{name}.elf')): raise RuntimeError('No application ELF generated')
            except Exception:
                if memory!='OCM': raise
                print('OCM hello build did not fit; rebuilding in reserved DDR',flush=True)
                linker.write_text(original_linker);memory=configure_linker(linker,fsbl,stage,False);component.build()
            print(f'RC_APP_MEMORY {name} {memory}',flush=True)
            elf=unique(location.rglob(f'{name}.elf'),'application ELF');shutil.copy2(elf,out/f'{name}.elf');shutil.copy2(linker,out/f'{name}.ld')
            maps=list(location.rglob('*.map'));shutil.copy2(unique(maps,'link map'),out/f'{name}.map')
            if stage==8: shutil.copy2(src/'nma_fpga_config.h',out/'nma_fpga_build_config.h')
            statuses[name]='PASS'
        except Exception as exc:
            print(f'RC_BUILD_FAIL {name}: {exc}',flush=True);statuses[name]='FAIL'
    source_hashes={str(path.relative_to(repo)).replace('\\','/'):hashlib.sha256(path.read_bytes()).hexdigest() for path in (repo/'sw').rglob('*') if path.is_file()}
    (out/'build_status.json').write_text(json.dumps(dict(xsa_sha256=hashlib.sha256(xsa.read_bytes()).hexdigest(),elf_sha256=hashlib.sha256((out/"nma_v111_full_demo.elf").read_bytes()).hexdigest(),profiles=profile,base_git_commit=commit,stages=statuses,source_sha256=source_hashes,model_fixture_sha256=hashlib.sha256((model/'model_fixture.h').read_bytes()).hexdigest()),indent=2)+'\n')
    if any(s!='PASS' for s in statuses.values()): raise RuntimeError('One or more stages failed')
finally:
    vitis.dispose()
