#define RC_STAGE 8
#define XPAR_CPU_CORE_CLOCK_FREQ_HZ 1000000000u
#define NMA_RC_BUILD_ID "0123456789012345678901234567890123456789"
#define main rc_target_main
#include "nma_rc_app.c"
#undef main
#include "nma_hal_mock.h"
static nma_mock_ctx_t mock;
static uint64_t test_ticks(void *ctx) {return ++((nma_mock_ctx_t*)ctx)->ticks;}
int main(void) {
    nma_config_t cfg;
    nma_hal_mock_init(&mock,&hal,131072,0);
    hal.get_time=test_ticks;
    nma_config_default(&cfg);cfg.cmdq_size=65;cfg.cplq_size=65;cfg.event_on_complete=1;
    if(nma_init(&dev,&hal,&cfg)!=NMA_OK) return 1;
    timeout=100000u;nma_rc_nonce=0xaabbccdd;
    return paired_benchmark(0x10000);
}
