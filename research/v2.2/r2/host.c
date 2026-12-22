#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "nma_operators.h"
#include "nma_golden.h"
#include "nma_hal_mock.h"
static nma_mock_ctx_t mock;
static nma_rt_ctx_t rt;
static nma_dev_t dev;
static nma_hal_t hal;
static int32_t x[17*64], y[17*64], ref[17*64], gamma_a[64], gamma_b[64], beta[64];
/* Independent bounded reference for the signed test vectors below. */
static void reference(const int32_t *a,const int32_t *g,const int32_t *b,int32_t *z)
{
    int64_t mean=0, energy=0, root=1;
    for (int k=0;k<64;k++) mean+=a[k];
    mean/=64;
    for (int k=0;k<64;k++) energy+=(a[k]-mean)*(a[k]-mean);
    while ((root+1)*(root+1)<=energy/64+1) root++;
    for (int k=0;k<64;k++) {
        int64_t t=((a[k]-mean)*g[k]) >> 15;
        z[k]=(int32_t)((t*((1LL<<30)/root))>>30)+(b ? b[k] : 0);
    }
}
static void exercise(unsigned n, int32_t *g, const int32_t *b)
{
    uint32_t start=rt.spad.cursor, objects=rt.spad.count;
    for (unsigned i=0; i<n; i++)
        reference(x+i*64,g,b,ref+i*64);
    memset(y,0xad,sizeof y);
    assert(nma_ln_rows(&rt,x,g,b,y,n,64,1)==NMA_OK);
    assert(!memcmp(y,ref,n*64*sizeof(*y)));
    assert(rt.spad.cursor==start && rt.spad.count==objects && !rt.spad.fault && !rt.ddr_cursor);
    assert(!rt.stats.cpu_fallback_ops);
}
int main(void)
{
    nma_config_t cfg;
    nma_config_default(&cfg);
    cfg.cmdq_size=cfg.cplq_size=65;
    nma_hal_mock_init(&mock,&hal,NMA_SPAD_BYTES_512K,0);
    assert(nma_init(&dev,&hal,&cfg)==NMA_OK);
    assert(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY)==NMA_OK);
    assert(nma_rt_configure(&rt,NMA_RT_M3,256,64,65536,393216)==NMA_OK);
    rt.spad.guards=1;
    for (int i=0;i<17*64;i++) x[i]=(i*19%253)-126;
    for (int j=0;j<64;j++) {gamma_a[j]=22000+j; beta[j]=j-16;}
    uint32_t outer;
    assert(nma_spad_alloc_bytes(&rt.spad,288,16,&outer)==NMA_OK);
    const unsigned sizes[]={1,2,15,16,17};
    for (unsigned v=0;v<=5;v++) {
        nma_r2_select(v);
        for (unsigned j=0;j<5;j++) {
            exercise(sizes[j],gamma_a,NULL);
            exercise(sizes[j],gamma_a,beta);
            gamma_a[2]+=80; beta[7]-=44;
            exercise(sizes[j],gamma_a,beta);
            memcpy(gamma_b,gamma_a,sizeof gamma_a);
            exercise(sizes[j],gamma_b,beta);
        }
        printf("HOST variant=%u shapes=5 parameter_versions=4 PASS\n",v);
    }
    nma_r2_select(4);
    uint32_t old=rt.spad.limit,mark=rt.spad.cursor;
    const uint32_t sizes4[]={256,256,256,256};
    rt.spad.limit=mark;
    while (nma_spad_alloc_preflight(&rt.spad,sizes4,4,16)!=NMA_OK) ++rt.spad.limit;
    exercise(17,gamma_a,beta);
    rt.spad.limit--;
    uint64_t ticks=mock.ticks;
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,17,64,1)==NMA_ERR_RANGE);
    assert(rt.spad.cursor==mark && ticks==mock.ticks);
    rt.spad.limit=old;
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,0,64,1)==NMA_ERR_INVAL);
    assert(nma_ln_rows(&rt,NULL,gamma_a,beta,y,1,64,1)==NMA_ERR_INVAL);
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,UINT32_MAX,64,1)==NMA_ERR_RANGE);
    assert(nma_ln_rows(&rt,x,gamma_a,beta,x+1,2,64,1)==NMA_ERR_INVAL);
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,1,1025,1)==NMA_ERR_UNSUPPORTED);
    dev.pending_ids[1]=1;
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,1,64,1)==NMA_ERR_BUSY);
    dev.pending_ids[1]=0;
    rt.ddr_size=240;
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,1,64,1)==NMA_ERR_RANGE);
    rt.ddr_size=4096;
    assert(ticks==mock.ticks);
    mock.inject_dma_err=1;
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,2,64,1)!=NMA_OK);
    assert(rt.spad.fault && rt.spad.count>1 && dev.recovery_required);
    assert(nma_ln_rows(&rt,x,gamma_a,beta,y,2,64,1)==NMA_ERR_STATE);
    puts("HOST limits, pending, alias, overflow, isolation PASS");
    return 0;
}
