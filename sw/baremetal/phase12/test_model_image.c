/* Host Mock validation of the exact deployment fixture, independent of JTAG. */
#include "model_image.h"
#include "model_fixture.h"
#include "nma_hal_mock.h"
#include <stdio.h>
#include <string.h>
#include <assert.h>
static nma_mock_ctx_t mock;
static nma_dev_t dev;
static nma_rt_ctx_t rt;
static int32_t layers[4096],out[4096];
int main(void)
{
    nma_hal_t hal; nma_config_t cfg; nma_gpt2_weights_t g; nma_vit_weights_t v;
    nma_gpt2_cfg_t gc=nma_gpt2_default_cfg();nma_vit_cfg_t vc=nma_vit_default_cfg();nma_model_report_t rep;
    unsigned modes[]={0,3,4};
    assert(!nma_gpt2_weights_init(&g,&gc,RC_SEED));assert(!nma_vit_weights_init(&v,&vc,RC_SEED));
    assert(rc_gpt_crc(&g)==RC_GPT_CRC && rc_vit_crc(&v)==RC_VIT_CRC);
    for (unsigned profile=0;profile<2;profile++) for(unsigned i=0;i<3;i++) {
        nma_hal_mock_init(&mock,&hal,profile?131072u:524288u,profile?1u:0u);
        nma_config_default(&cfg);cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
        assert(nma_init(&dev,&hal,&cfg)==NMA_OK);assert(nma_rt_init(&rt,&dev,NMA_POLICY_HW_ONLY)==NMA_OK);
        assert(nma_rt_configure(&rt,(nma_rt_mode_t)modes[i],256,64,0x10000,0x60000)==NMA_OK);rt.spad.guards=1;
        assert(nma_model_tiny_gpt2_forward_layers(&rt,&g,rc_tokens,out,&rep,layers)==NMA_OK);
        assert(!memcmp(layers,rc_gpt_layers,sizeof(layers))&&!memcmp(out,rc_gpt_logits,sizeof(out))&&!rep.cpu_macs && rep.hw_macs==3538944);
        assert(nma_model_tiny_vit_forward_layers(&rt,&v,rc_image,out,&rep,layers)==NMA_OK);
        assert(!memcmp(layers,rc_vit_layers,sizeof(layers))&&!memcmp(out,rc_vit_logits,sizeof(rc_vit_logits))&&!rep.cpu_macs && rep.hw_macs==3343360);
        assert(!rt.spad.count&&!rt.spad.fault);
        printf("HOST_MOCK fixture SPAD=%u M%u GPT+ViT bit-exact PASS\n",dev.caps.spad_bytes,modes[i]);
    }
    nma_gpt2_weights_free(&g);nma_vit_weights_free(&v);return 0;
}
