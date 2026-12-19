/* Minimal PS-only standalone smoke. No accelerator or DDR test dependency. */
#include <stdint.h>
#include "xil_printf.h"
#include "xil_cache.h"
#ifdef SDT
#include "xiltimer.h"
#include "xtimer_config.h"
#else
#include "xtime_l.h"
#endif
volatile uint32_t nma_rc_result __attribute__((aligned(64)))=0xffffffffu;
volatile uint32_t nma_rc_runtime __attribute__((aligned(64)))=0u;
volatile uint32_t nma_rc_nonce __attribute__((aligned(64)));
int main(void)
{
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_nonce,sizeof(nma_rc_nonce));
    Xil_DCacheInvalidateRange((INTPTR)&nma_rc_runtime,sizeof(nma_rc_runtime));
    (void)nma_rc_runtime;
    xil_printf("RC_BEGIN stage=1 nonce=%08x\n",(unsigned)nma_rc_nonce);
    xil_printf("RC_PS_HELLO timer_hz=%u\n",(unsigned)COUNTS_PER_SECOND);
    nma_rc_result=0;Xil_DCacheFlushRange((INTPTR)&nma_rc_result,sizeof(nma_rc_result));
    xil_printf("RC_END stage=1 nonce=%08x result=0\n",(unsigned)nma_rc_nonce);return 0;
}
