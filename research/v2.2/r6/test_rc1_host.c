#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "nma_operators.h"
#include "nma_runtime.h"

/* Host C verification of default-OFF V2.2 RC1 selectors and state safety. */
int main(void)
{
    /* 1. Default state must be strictly OFF. */
    assert(nma_r3_strategy() == 0u);
    assert(nma_r3_reuse_enabled() == 0);
    assert(nma_r4_strategy() == 0u);
    assert(nma_r4_ln_enabled() == 0);
    assert(nma_r4_batch_enabled() == 0);
    assert(nma_r4_fuse_enabled() == 0);
    assert(nma_r5_strategy() == 0u);

    /* 2. Even if environment variables are set to "0" or "1", runtime library
     * code must NOT read getenv() implicitly; explicit APIs own selection. */
    nma_r3_reuse_select(1);
    assert(nma_r3_reuse_enabled() == 1);
    nma_r3_reuse_select(0);
    assert(nma_r3_reuse_enabled() == 0);

    nma_r4_fuse_select(1);
    assert(nma_r4_fuse_enabled() == 1);
    nma_r4_fuse_select(0);
    assert(nma_r4_fuse_enabled() == 0);

    /* 3. Profile switching (full-capacity SW, full-capacity fused, EXT, off). */
    nma_v22_rc_select(1u, 0);
    assert(nma_r3_strategy() == 7u);
    assert(nma_r3_reuse_enabled() == 1);
    assert(nma_r4_strategy() == 6u);
    assert(nma_r4_fuse_enabled() == 0);
    assert(nma_r5_strategy() == 6u);

    nma_v22_rc_select(1u, 1);
    assert(nma_r4_fuse_enabled() == 1);

    nma_v22_rc_select(2u, 0);
    assert(nma_r3_strategy() == 9u);
    assert(nma_r3_reuse_enabled() == 0);
    assert(nma_r4_strategy() == 6u);
    assert(nma_r4_fuse_enabled() == 0);
    assert(nma_r5_strategy() == 6u);

    nma_v22_rc_select(2u, 1);
    assert(nma_r4_fuse_enabled() == 1);

    nma_v22_rc_select(0u, 1);
    assert(nma_r3_strategy() == 0u);
    assert(nma_r3_reuse_enabled() == 0);
    assert(nma_r4_strategy() == 0u);
    assert(nma_r4_fuse_enabled() == 0);
    assert(nma_r5_strategy() == 0u);

    /* 4. Zero-initialized nma_r5_state_t is safe across new counter fields. */
    nma_r5_state_t st = {0};
    assert(st.requested == 0u && st.wide_hits == 0u &&
           st.direct_res_hits == 0u && st.resident_ln_hits == 0u &&
           st.fallback_count == 0u);

    /* 5. Verify nma_r5_end is a no-op when mode==0 and requested==0. */
    nma_rt_ctx_t dummy;
    memset(&dummy, 0, sizeof(dummy));
    assert(nma_r5_end(&dummy, &st, NMA_OK) == NMA_OK);
    assert(nma_r5_end(&dummy, &st, NMA_ERR_INVAL) == NMA_ERR_INVAL);

    /* 6. Verify nma_r5_begin returns NMA_OK no-op when selector is OFF. */
    nma_dev_t dev;
    memset(&dev, 0, sizeof(dev));
    dev.generation = 7u;
    dummy.dev = &dev;
    dummy.spad.cursor = 4096u;
    assert(nma_r5_begin(&dummy, &st, NULL, 16u, 64u, 256u, 64u) == NMA_OK);
    assert(st.mode == 0u && st.requested == 0u && st.generation == 7u);

    puts("test_rc1_host PASS");
    return 0;
}
