from pathlib import Path
p=Path('sw/operators/nma_ops_matrix.c');s=p.read_text()
s=s.replace('(strategy == 6u || strategy == 7u)','(strategy == 6u || strategy == 7u || strategy == 8u)')
s=s.replace('if (multi && group == 2u) {','if (multi && group == 2u && strategy != 8u) {')
a=s.index('            if (post) {\n                int8_t q[TILE_BYTES];')
b=s.index('            } else {\n                int32_t tile',a)
body=s[a:b]
body=body.replace('                int8_t q[TILE_BYTES];','                int8_t q[TILE_BYTES];\n                uint32_t qslot=sp_q+(multi?slot*TILE_BYTES:0u);').replace('cc, 0, 0, sp_q,','cc, 0, 0, qslot,').replace('cc,sp_q,','cc,qslot,').replace('rt, sp_q, q,','rt, qslot, q,')
s=s[:a]+body+s[b:]
p.write_text(s)
