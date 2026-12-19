#!/usr/bin/env bash
set -euo pipefail
repo=$(cd "$(dirname "$0")/../../.." && pwd)
out=$(realpath -m "${1:?Output directory required}")
mkdir -p "$out"
cc -std=c11 -O2 -I "$repo/sw/include" -I "$repo/sw/baremetal/phase12" \
 "$repo/sw/baremetal/phase12/generate_model_image.c" "$repo/sw/driver/nma_driver.c" \
 "$repo/sw/golden/nma_golden.c" "$repo"/sw/runtime/*.c "$repo"/sw/operators/*.c \
 "$repo"/sw/models/*.c "$repo/sw/benchmark/nma_cpu_baseline.c" -o "$out/model_generator"
(cd "$out" && ./model_generator)
rm "$out/model_generator"
python3 - "$out" <<'PY'
import hashlib,json,pathlib,sys,zlib
p=pathlib.Path(sys.argv[1]); files={x.name:dict(bytes=x.stat().st_size,sha256=hashlib.sha256(x.read_bytes()).hexdigest()) for x in sorted(p.glob('*.bin'))}
for m in ('gpt','vit'):
 files[m+'_weights.bin']['crc32']=f'{zlib.crc32((p/(m+"_weights.bin")).read_bytes()):08x}'
(p/'models.json').write_text(json.dumps(dict(seed=20261218,endianness='little',gpt=dict(shape='L4/H64/Heads4/FFN256/S16/V256',outputs=4096,useful_macs=3538944,layers=4,layer_elements=1024),vit=dict(shape='16x16/P4/Ch4/L4/H64/Heads4/FFN256/C16',outputs=16,useful_macs=3343360,layers=4,layer_elements=1024),files=files),indent=2)+'\n')
PY
