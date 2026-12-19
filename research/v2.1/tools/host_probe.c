/* Research only. Link against an isolated V1.11 software snapshot.
 * We intentionally collect no time estimates from the Host Mock. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include "nma_models.h"
#include "nma_hal_mock.h"
#include "nma_operators.h"
#define CHECK(x) do { if (!(x)) {fprintf(stderr,"check failed at %d: %s\n",__LINE__,#x); exit(2);} } while(0)
unsigned int kcap,rolling;
static unsigned desc,gemm,acc,max_k;
static uint64_t mac,old_c;
void probe_desc(const uint32_t *d){
    desc++;
    if ((d[0]&255u)==NMA_OP_TENSOR_GEMM) {
        uint32_t mn=(d[5]&65535u)*(d[5]>>16), k=(d[6]&65535u)*4u;
        gemm++; mac+=(uint64_t)mn*k;
        if(k>max_k) max_k=k;
        if(d[7]&NMA_DESC_F_GEMM_ACC){acc++; old_c+=(uint64_t)mn*4u;}
    }
}
static uint32_t next_word(uint32_t *p){
    uint32_t s=*p; s^=s<<13; s^=s>>17; s^=s<<5; return *p=s;
}
static nma_mock_ctx_t mem;
static nma_dev_t dev;
static nma_hal_t hal;
static nma_rt_ctx_t rt;
static const uint32_t magic=0x519aca7eu;
static void init_probe(unsigned md,unsigned guard,unsigned budget){
    nma_config_t cfg;
    nma_hal_mock_init(&mem,&hal,NMA_SPAD_BYTES_512K,0);
    nma_config_default(&cfg);
    cfg.cmdq_size=65; cfg.cplq_size=65; cfg.event_on_complete=1;
    CHECK(nma_init(&dev,&hal,&cfg)==NMA_OK);
    CHECK(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY)==NMA_OK);
    CHECK(nma_rt_configure(&rt,(nma_rt_mode_t)md,256,64,0x10000,0x60000)==NMA_OK);
    CHECK(rt.spad.base==9280 && rt.spad.limit==524288 && budget<=rt.spad.limit && budget>=rt.spad.base+4);
    rt.spad.guards=(uint8_t)guard; rt.spad.limit=budget-4;
    CHECK(nma_spad_write32(&dev,rt.spad.limit,magic)==NMA_OK);
    desc=gemm=acc=max_k=0; mac=old_c=0;
}
static void clean_check(void){
    uint32_t value=0;
    CHECK(nma_spad_read32(&dev,rt.spad.limit,&value)==NMA_OK && value==magic);
    CHECK(rt.spad.cursor==rt.spad.base && !rt.spad.count && !rt.spad.fault);
    CHECK(rt.spad.highwater<=rt.spad.limit && !rt.stats.cpu_fallback_ops && !rt.stats.gemm_cpu_macs);
    CHECK(!mem.hw_events && rt.stats.descriptors==rt.stats.completions);
    for(size_t i=0;i<sizeof(dev.pending_ids);i++) CHECK(!dev.pending_ids[i]);
}
static void full(unsigned vit,unsigned seed,unsigned guard,unsigned md,unsigned budget,const char *name){
    uint32_t rng=seed;
    int32_t a[4096],b[4096],an[4096],bn[4096];
    nma_status_t st;
    nma_model_report_t report;
    init_probe(md,guard,budget);
    memset(a,0x55,sizeof a);memset(an,0x55,sizeof an);
    memset(b,0xaa,sizeof b);memset(bn,0xaa,sizeof bn);
    if(vit){
        int8_t image[1024]; nma_vit_cfg_t cfg=nma_vit_default_cfg(); nma_vit_weights_t w;
        CHECK(nma_vit_weights_init(&w,&cfg,seed)==0);
        for(unsigned i=0;i<1024;i++) image[i]=(int8_t)((int)(next_word(&rng)%32)-16);
        nma_model_tiny_vit_cpu_ref_layers(&w,image,b,bn);
        st=nma_model_tiny_vit_forward_layers(&rt,&w,image,a,&report,an);
        nma_vit_weights_free(&w);
    }else{
        uint32_t tokens[16];nma_gpt2_cfg_t cfg=nma_gpt2_default_cfg();nma_gpt2_weights_t w;
        CHECK(nma_gpt2_weights_init(&w,&cfg,seed)==0);
        for(unsigned i=0;i<16;i++) tokens[i]=next_word(&rng)%cfg.vocab_size;
        nma_model_tiny_gpt2_cpu_ref_layers(&w,tokens,b,bn);
        st=nma_model_tiny_gpt2_forward_layers(&rt,&w,tokens,a,&report,an);
        nma_gpt2_weights_free(&w);
    }
    clean_check();
    if(st==NMA_OK){
        CHECK(!memcmp(a,b,(vit?16u:4096u)*sizeof(int32_t)) && !memcmp(an,bn,sizeof an));
        CHECK(mac==(vit?3346432u:3538944u));
    } else CHECK(st==NMA_ERR_RANGE && budget!=524288);
    printf("%s,%s,%u,%u,M%u,%u,%s,%u,%u,%u,%u,%u,%llu,%llu,%llu,%llu\n",
        name,vit?"TinyViT":"TinyGPT2",seed,guard,md,budget,st==NMA_OK?"PASS":"RANGE",
        rt.spad.highwater,desc,gemm,acc,max_k,(unsigned long long)mac,(unsigned long long)old_c,
        (unsigned long long)rt.stats.ddr_host_bytes_in,(unsigned long long)rt.stats.ddr_host_bytes_out);
}
/* Independent dot-product check, covering tails, multiple output rows and INT8 extremes. */
static void dot(unsigned md,unsigned m,unsigned n,unsigned k,unsigned pattern){
    int8_t *a=malloc(m*k), *b=malloc(n*k); int32_t *c=calloc(m*n,sizeof *c);
    CHECK(a && b && c); init_probe(md,1,524288);
    uint32_t rng=19;
    for(unsigned i=0;i<m*k;i++) a[i]=(int8_t)(pattern? -128:(int)(next_word(&rng)%256)-128);
    for(unsigned i=0;i<n*k;i++) b[i]=(int8_t)(pattern==1?-128:pattern==2?127:(int)(next_word(&rng)%256)-128);
    CHECK(nma_op_int8_gemm(&rt,a,b,NULL,c,m,n,k,0,NMA_ACT_NONE,0)==NMA_OK);
    clean_check(); CHECK(mac==(uint64_t)m*n*k);
    for(unsigned r=0;r<m;r++) for(unsigned j=0;j<n;j++){
        int64_t sum=0;for(unsigned i=0;i<k;i++) sum+=(int)a[r*k+i]*b[i*n+j];
        CHECK(sum==c[r*n+j]);
    }
    free(a);free(b);free(c);
}
int main(void){
    static const unsigned sizes[]={16384,20480,21620,21624,21924,21928,23668,23672,23972,23976,24576,29060,29064,29364,29368,30836,30840,31140,31144,32768,32832,32836,33140,33144,40960,43396,43400,43700,43704,47168,47172,47476,47480,49152,524288};
    static const unsigned shapes[][3]={{4,4,4},{4,16,16},{12,20,32},{16,16,64},{20,48,64},{32,64,256},{16,64,68},{16,16,1024},{16,256,64}};
    unsigned tested=0;
    for(unsigned v=0;v<8;v++){
#ifdef ORIGINAL
        if(v!=0)continue;
#else
        if(v==0)continue;
#endif
        const char *names[]={"base","exact","roll","k32","k64","k256","roll_k64","roll_k256"};
        const unsigned caps[]={16,16,16,32,64,256,64,256};
        kcap=caps[v];rolling=(v==2||v>=6);
        for(unsigned md=(v?3u:2u);md<=4;md++) {
            for(unsigned t=0;t<2;t++){
                for(unsigned i=0;i<sizeof(sizes)/sizeof(sizes[0]);i++)
                    full(t,20261218,1,md,sizes[i],names[v]);
                full(t,20261219,1,md,524288,names[v]);
                full(t,20261220,0,md,524288,names[v]);
            }
            for(unsigned j=0;j<sizeof(shapes)/sizeof(shapes[0]);j++) for(unsigned p=0;p<3;p++){
                dot(md,shapes[j][0],shapes[j][1],shapes[j][2],p); tested++;
            }
        }
    }
    fprintf(stderr,"%u independent GEMM checks passed\n",tested);
    return 0;
}
