from pathlib import Path
import os,re
out=Path(os.environ['OUT'])
files={'nma_ops_sfu.c':'sw/operators/nma_ops_sfu.c','nma_model_tiny_gpt2.c':'sw/models/nma_model_tiny_gpt2.c','nma_model_tiny_vit.c':'sw/models/nma_model_tiny_vit.c','sw_val_phase6_models.c':'dv/system/sw_validation/tests/c/sw_val_phase6_models.c'}
# Restore actual corrected R3 source overlay into the new tree.
for name,path in files.items():
 p=Path(path);q=out/'r3a_before'/path;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(p.read_bytes())
 p.write_bytes((out/'combo_recovery_clean/sources'/name).read_bytes())
for path in [*files.values(),'sw/include/nma_operators.h','sw/operators/nma_ops_matrix.c','dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c']:
 p=Path(path);q=out/'r3_actual'/path;q.parent.mkdir(parents=True,exist_ok=True);q.write_bytes(p.read_bytes())
p=Path(files['nma_ops_sfu.c']);s=p.read_text()
s=s.replace('static _Thread_local unsigned ln_variant;','''static _Thread_local unsigned ln_variant;
static _Thread_local unsigned r4_variant;
void nma_r4_select(unsigned v){r4_variant=v;}
unsigned nma_r4_strategy(void){return r4_variant;}
int nma_r4_ln_enabled(void){return r4_variant==1||r4_variant==3||r4_variant==4||r4_variant>=5;}
int nma_r4_batch_enabled(void){return r4_variant==2||r4_variant==3||r4_variant>=5;}
''')
s=s.replace('nma_status_t nma_ln_rows(nma_rt_ctx_t *rt, const int32_t *x, const int32_t *g,','static nma_status_t ln_rows_impl(nma_rt_ctx_t *rt, const int32_t *x, const int32_t *g,',1)
s=s.replace('uint32_t len, int32_t eps)\n{\n    const unsigned v = ln_variant;','uint32_t len, int32_t eps, int8_t *quant)\n{\n    const unsigned v = ln_variant;',1)
s=s.replace('if (!rt || !x || !g || !y || !rows || !len || v > 5u)','if (!rt || !x || !g || (!y&&!quant) || !rows || !len || v > 5u)',1)
s=s.replace('if (v == 0u) {','if (v == 0u) {\n        if(quant)return NMA_ERR_UNSUPPORTED;',1)
s=s.replace('    if ((x != y && ln_overlap(x,all,y,all)) || ln_overlap(g,bytes,y,all) ||\n        (b && ln_overlap(b,bytes,y,all))) return NMA_ERR_INVAL;','''    if (quant) {
        if(v!=4||all/4>1024||all%16||ln_overlap(x,all,quant,all/4)||
           ln_overlap(g,bytes,quant,all/4)||(b&&ln_overlap(b,bytes,quant,all/4)))
            return NMA_ERR_UNSUPPORTED;
    } else if ((x != y && ln_overlap(x,all,y,all)) || ln_overlap(g,bytes,y,all) ||
        (b && ln_overlap(b,bytes,y,all))) return NMA_ERR_INVAL;''')
s=s.replace('    nma_status_t st;\n    for (; block;', '''    nma_status_t st;
    const int rq_batch=quant&&(r4_variant==4||r4_variant>=5);
    if(quant&&rq_batch){
        uint32_t events;
        st=nma_reg_read(dev,NMA_REG_EVENT_STATUS,&events);
        if(st!=NMA_OK)return st;
        if(events&0x8000u)return NMA_ERR_STATE;
    }
    for (; block;''',1)
s=s.replace('uint32_t sizes[] = {size,bytes,b ? bytes : size,size};','uint32_t sizes[] = {size,bytes,b ? bytes : size,b ? size : size/4,size/4};',1)
s=s.replace('if (block > rows || block > rt->batch_size || block >= dev->cfg.cmdq_size ||\n            block >= dev->cfg.cplq_size) continue;', '''if (block > rows || block+(rq_batch?1u:0u) > rt->batch_size ||
            block+(rq_batch?1u:0u) >= dev->cfg.cmdq_size ||
            block+(rq_batch?1u:0u) >= dev->cfg.cplq_size ||
            (quant&&(block*len%4||rows%block&&((rows%block)*len%4)))) continue;''',1)
s=s.replace('st = nma_spad_alloc_preflight(a,sizes,b ? 4u : 3u,16u);','st = nma_spad_alloc_preflight(a,sizes,(b ? 4u : 3u)+(quant?1u:0u),16u);',1)
s=s.replace('uint32_t sx, sg, sb = 0, sy;','uint32_t sx, sg, sb = 0, sy, sq=0;',1)
s=s.replace('if (st == NMA_OK) st = nma_spad_alloc_bytes(a,bytes*block,16,&sy);','''if (st == NMA_OK) st = nma_spad_alloc_bytes(a,bytes*block,16,&sy);
    if(st==NMA_OK&&quant)st=nma_spad_alloc_bytes(a,len*block,16,&sq);
    if(quant)printf("[R4_LN] effective=%d block=%u rows=%u len=%u sy=%u sq=%u\\n",rq_batch?2:1,block,rows,len,sy,sq);''',1)
s=s.replace('        nma_desc_t ds[16];','        nma_desc_t ds[17];',1)
s=s.replace('        if (v <= 2u) {','''        if(quant){
            nma_desc_init_compute(ds+n,NMA_OP_REQUANT_I8,0,sy,0,0,sq,1,1,
                (uint16_t)(n*len),NMA_DESC_F_PACK_I8|NMA_DESC_F_SFU_LUT_OR_RND,1,0,0,0,0,0,0,0,0,0,0);
            if(rq_batch){
                for(uint32_t j=0;j<=n;j++)nma_desc_set_events(ds+j,j?0x8000:0,j<n?0x8000:0,j?0x8000:0);
                st=nma_rt_submit_wait(rt,ds,n+1);
            }else{
                st=nma_rt_submit_wait(rt,ds,n);
                if(st==NMA_OK)st=r3_submit(rt,ds+n,1,0);
            }
        } else if (v <= 2u) {''',1)
# r3_submit defined later; original RQ uses nma_submit/wait, explicit code.
s=s.replace('if(st==NMA_OK)st=r3_submit(rt,ds+n,1,0);','''if(st==NMA_OK){
                    uint16_t tid;nma_completion_t cpl;
                    st=nma_submit(dev,ds+n,&tid);
                    if(st==NMA_OK)st=nma_wait(dev,tid,&cpl,rt->timeout_ticks);
                    if(st==NMA_OK&&cpl.task_id!=tid)st=NMA_ERR_HW_ERROR;
                }''',1)
s=s.replace('st = nma_rt_read_from_spad(rt,sy,y+r*len,n*bytes);','st = quant?nma_rt_read_from_spad(rt,sq,quant+r*len,n*len):nma_rt_read_from_spad(rt,sy,y+r*len,n*bytes);',1)
s=s.replace('rt->stats.hw_ops += n;\n        rt->stats.tiles_executed += n;','rt->stats.hw_ops += n+(quant!=NULL);\n        rt->stats.tiles_executed += n+(quant!=NULL);',1)
a=s.index('/* Research selector, default')
s=s[:a]+'''nma_status_t nma_ln_rows(nma_rt_ctx_t *rt,const int32_t *x,const int32_t *g,const int32_t *b,int32_t *y,uint32_t rows,uint32_t len,int32_t eps)
{
    return ln_rows_impl(rt,x,g,b,y,rows,len,eps,NULL);
}
nma_status_t nma_ln_rows_requant_i8(nma_rt_ctx_t *rt,const int32_t *x,const int32_t *g,const int32_t *b,int32_t *y,int8_t *q,uint32_t rows,uint32_t len,int32_t eps)
{
    nma_status_t st;
    if(nma_r4_ln_enabled()){
        st=ln_rows_impl(rt,x,g,b,NULL,rows,len,eps,q);
        if(st==NMA_OK)return st;
        if(rt->spad.fault||rt->dev->recovery_required|| (st!=NMA_ERR_RANGE&&st!=NMA_ERR_UNSUPPORTED))return st;
        printf("[R4_LN] effective=0 reason=resource_or_shape\\n");
    }
    st=nma_ln_rows(rt,x,g,b,y,rows,len,eps);
    if(st==NMA_OK)st=nma_op_sfu_requant(rt,y,q,rows*len,1,1);
    return st;
}

'''+s[a:]
# actual event setter spelling checked separately.
p.write_text(s)
p=Path('sw/include/nma_operators.h');s=p.read_text();i=s.rfind('#ifdef __cplusplus')
s=s[:i]+'''void nma_r4_select(unsigned v);
unsigned nma_r4_strategy(void);
int nma_r4_ln_enabled(void);
int nma_r4_batch_enabled(void);
nma_status_t nma_ln_rows_requant_i8(nma_rt_ctx_t *,const int32_t *,const int32_t *,const int32_t *,int32_t *,int8_t *,uint32_t,uint32_t,int32_t);
\n'''+s[i:];p.write_text(s)
for name in ['nma_model_tiny_gpt2.c','nma_model_tiny_vit.c']:
 p=Path(files[name]);s=p.read_text()
 pattern=r'st = nma_ln_rows\(rt, x_i32, ([^,]+), ([^,]+), tmp_m, (seq|np), dm, 1\);\n\s+if \(st != NMA_OK\) goto \w+;\n\s+st = nma_op_sfu_requant\(rt, tmp_m, x_i8, \3 \* dm, 1u, 1\);'
 s,n=re.subn(pattern,r'st = nma_ln_rows_requant_i8(rt,x_i32,\1,\2,tmp_m,x_i8,\3,dm,1);',s)
 assert n==(3 if 'gpt2' in name else 2)
 p.write_text(s)
p=Path('sw/operators/nma_ops_matrix.c');s=p.read_text()
s=s.replace('                nma_desc_t d;\n                if (gelu) {','''                nma_desc_t d;
                nma_desc_t pair[2];
                int batched=gelu&&nma_r4_batch_enabled();
                if(batched){
                    uint32_t events;
                    st=nma_reg_read(rt->dev,NMA_REG_EVENT_STATUS,&events);
                    if(st!=NMA_OK||(events&0x8000u)){st=NMA_ERR_STATE;goto done;}
                }
                if (gelu) {''',1)
s=s.replace('                    st = nma_rt_submit_wait(rt, &d, 1);\n                    if (st != NMA_OK) goto done;','''                    if(batched){pair[0]=d;nma_desc_set_events(pair,0,0x8000,0);}
                    else {st = nma_rt_submit_wait(rt, &d, 1);if (st != NMA_OK) goto done;}''',1)
s=s.replace('                st = nma_rt_submit_wait(rt, &d, 1);\n                if (st == NMA_OK) st = nma_rt_read_from_spad','''                if(batched){
                    pair[1]=d;nma_desc_set_events(pair+1,0x8000,0,0x8000);
                    st=nma_rt_submit_wait(rt,pair,2);
                    printf("[R4_FFN] effective=batch cc=%u q=%u len=%u shift=%u\\n",cc,sp_q,tm*tn,req_shift);
                }else st = nma_rt_submit_wait(rt, &d, 1);
                if (st == NMA_OK) st = nma_rt_read_from_spad''',1)
p.write_text(s)
p=Path('dv/system/sw_validation/dpi/nma_sw_dpi_bridge.c');s=p.read_text().replace('    if (strcmp(test_name, "r3_sm") == 0) {','''    const char *r4=getenv("NMA_R4");
    if(!r4)r4="0";
    if(r4[0]<'0'||r4[0]>'9'||r4[1]){*rc=98;return;}
    nma_r4_select((unsigned)(r4[0]-'0'));
    printf("[R4_POLICY] variant=%s\\n",r4);
    if (strcmp(test_name, "r3_sm") == 0) {''')
p.write_text(s)
