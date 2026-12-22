#include "nma_operators.h"
#include "nma_golden.h"
#include "nma_hal_mock.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
static nma_mock_ctx_t mock;
static nma_hal_t hal;
static nma_dev_t dev;
static nma_rt_ctx_t rt;
int main(void){
    nma_config_t cfg;
    nma_config_default(&cfg);
    cfg.cmdq_size=cfg.cplq_size=65;
    nma_hal_mock_init(&mock,&hal,NMA_SPAD_BYTES_512K,0);
    assert(nma_init(&dev,&hal,&cfg)==NMA_OK);
    assert(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY)==NMA_OK);
    assert(nma_rt_configure(&rt,NMA_RT_M3,256,64,65536,393216)==NMA_OK);
    rt.spad.guards=1;
    int32_t x[340],p[340],r[340];
    int8_t q[340],qr[340];
    unsigned shapes[]={1,2,15,16,17};
    for(unsigned v=0;v<=6;v++){
        nma_r3_select(v);
        for(unsigned z=0;z<5;z++)for(int causal=0;causal<2;causal++){
            unsigned rows=shapes[z],cols=20;
            for(unsigned i=0;i<rows*cols;i++)x[i]=z==0?0:z==1?-1024:z==2?(i%2?32767:-32768):(int32_t)(i*1873%20001)-10000;
            for(unsigned i=0;i<rows;i++){
                if(causal)nma_golden_causal_softmax_q15(x+i*cols,r+i*cols,cols,i);
                else nma_golden_softmax_q15(x+i*cols,r+i*cols,cols);
            }
            nma_golden_requant_i8(r,qr,rows*cols,9,1);
            assert(nma_r3_softmax(&rt,x,p,q,rows,cols,causal)==NMA_OK);
            assert(!memcmp(q,qr,rows*cols));
            if(v<4||v==6)assert(!memcmp(p,r,rows*cols*4));
            assert(rt.spad.cursor==rt.spad.base&&!rt.spad.count&&!rt.spad.fault&&!rt.ddr_cursor);
        }
    }
    nma_r3_select(3);
    assert(nma_r3_softmax(&rt,x,p,q,17,16,1)==NMA_ERR_INVAL);
    assert(nma_r3_softmax(&rt,x,p,q,UINT32_MAX,20,0)==NMA_ERR_INVAL);
    assert(nma_r3_softmax(&rt,x,x,q,16,20,1)==NMA_ERR_INVAL);
    puts("R3 HOST PASS");
}
