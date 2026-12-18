#include <stdio.h>
#include "nma_driver.h"
#include "nma_hal_mock.h"

int main(void)
{
    nma_mock_ctx_t ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;

    nma_hal_mock_init(&ctx, &hal, NMA_SPAD_BYTES_512K, 1u);
    if (nma_init(&dev, &hal, NULL) != NMA_OK)
        return 1;

    nma_spad_write32(&dev, 0x4000u, 0x04030201u);
    nma_spad_write32(&dev, 0x4040u, 0x08070605u);
    nma_desc_init_compute(&desc, NMA_OP_VDOT_INT8, 0u,
                          0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    if (nma_submit(&dev, &desc, &tid) != NMA_OK)
        return 2;
    if (nma_wait(&dev, tid, &cpl, 1000u) != NMA_OK)
        return 3;
    printf("PASS: example_basic_gemm task_id=%u result=%u\n",
           (unsigned)cpl.task_id, (unsigned)cpl.result);
    return 0;
}
