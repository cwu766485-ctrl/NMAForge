#include <stdlib.h>
#include "nma_operators.h"
extern int sw_val_run_r2(nma_dev_t *,uint32_t,uint32_t);
#include <stdio.h>
#include <string.h>
#include "svdpi.h"
#include "nma_driver.h"
#include "nma_hal_dpi.h"

/* Gate entry points implemented under dv/system/sw_validation/tests/c/ */
extern int sw_val_run_gate1(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_gate2(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_gate3(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_gate4(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_gate5(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_gate6(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_gate7(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_phase4_ops(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_phase6_models(nma_dev_t *dev, uint32_t seed, uint32_t case_id);

extern int sw_val_run_phase8(nma_dev_t *dev, uint32_t seed, uint32_t case_id);

extern int sw_val_run_phase10_scan(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_phase10(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_phase21_budget(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_phase21_gemm(nma_dev_t *dev, uint32_t seed, uint32_t case_id);
extern int sw_val_run_phase9(nma_dev_t *dev, uint32_t seed, uint32_t case_id);

static int run_smoke(nma_dev_t *dev)
{
    nma_caps_t caps;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    uint32_t val = 0u;

    if (nma_probe(dev, &caps) != NMA_OK)
        return 1;
    if (caps.version != NMA_VERSION_A10)
        return 2;
    if (nma_spad_write32(dev, 0x4000u, 0x04030201u) != NMA_OK)
        return 3;
    if (nma_spad_write32(dev, 0x4040u, 0x08070605u) != NMA_OK)
        return 4;
    nma_desc_init_compute(&desc, NMA_OP_VDOT_INT8, 0u,
                          0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    if (nma_submit(dev, &desc, &tid) != NMA_OK)
        return 5;
    if (nma_wait(dev, tid, &cpl, 50000u) != NMA_OK)
        return 6;
    if (cpl.result != 70u)
        return 7;
    if (nma_spad_read32(dev, 0x4080u, &val) != NMA_OK || val != 70u)
        return 8;
    printf("[SW_VAL_SMOKE_PASS] version=0x%08x spad_bytes=%u vdot_result=%u\n",
           caps.version, caps.spad_bytes, val);
    return 0;
}

static int run_cnm_disabled_check(nma_dev_t *dev)
{
    nma_caps_t caps;
    nma_desc_t desc;
    nma_completion_t cpl;
    uint16_t tid = 0u;
    uint32_t val = 0u;

    if (nma_probe(dev, &caps) != NMA_OK)
        return 1;
    if (caps.has_cnm != 0u) {
        fprintf(stderr, "FAIL: expected has_cnm=0, got %u\n", caps.has_cnm);
        return 2;
    }
    nma_spad_write32(dev, 0x4000u, 0x04030201u);
    nma_spad_write32(dev, 0x4040u, 0x08070605u);
    nma_desc_init_compute(&desc, NMA_OP_BANKED_VDOT, 0u,
                          0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    nma_dpi_sv_set_test_ctrl(0u, 0u, 0u);
    if (nma_submit(dev, &desc, &tid) != NMA_OK)
        return 3;
    if (nma_wait(dev, tid, &cpl, 50000u) != NMA_ERR_HW_ERROR)
        return 4;
    if (cpl.status != NMA_CPL_STATUS_ERROR || cpl.error_code != NMA_HW_ERR_OP)
        return 5;
    if (nma_recover(dev, 50000u) != NMA_OK)
        return 6;

    /* General INT8 VDOT must still work when CNM is disabled */
    nma_desc_init_compute(&desc, NMA_OP_VDOT_INT8, 0u,
                          0x4000u, 0x4040u, 0u, 0x4080u,
                          1u, 1u, 1u, 0u, 0u, NMA_ACT_NONE, 0u,
                          0u, 0u, 0u, 0u, 0u, 0u, 0u, 0u);
    if (nma_submit(dev, &desc, &tid) != NMA_OK)
        return 7;
    if (nma_wait(dev, tid, &cpl, 50000u) != NMA_OK)
        return 8;
    if (nma_spad_read32(dev, 0x4080u, &val) != NMA_OK || val != 70u)
        return 9;
    printf("[SW_VAL_CNM_DISABLED_PASS] has_cnm=0 banked_vdot=ERR_OP general_vdot=70\n");
    return 0;
}

extern int sw_val_run_r3(nma_dev_t *,uint32_t,uint32_t);

void nma_sw_test_entry(const char *test_name, unsigned int seed,
                       unsigned int case_id, int *rc)
{
    nma_dpi_ctx_t dpi_ctx;
    nma_hal_t hal;
    nma_dev_t dev;
    int status = 0;

    nma_hal_dpi_init(&dpi_ctx, &hal);
    if (nma_init(&dev, &hal, NULL) != NMA_OK) {
        fprintf(stderr, "FAIL: nma_init failed in nma_sw_test_entry\n");
        *rc = 99;
        return;
    }

    const char *policy = getenv("NMA_R2");
    if (!policy) policy = "0";
    if (policy[0] < '0' || policy[0] > '5' || policy[1]) { *rc=98; return; }
    nma_r2_select((unsigned)(policy[0]-'0'));
    printf("[R2_POLICY] variant=%s\n",policy);
    const char *r3 = getenv("NMA_R3");
    if(!r3)r3="0";
    if(r3[0]<'0'||r3[0]>'9'||r3[1]){*rc=98;return;}
    nma_r3_select((unsigned)(r3[0]-'0'));
    printf("[R3_POLICY] variant=%s\n",r3);
    const char *r4=getenv("NMA_R4");
    if(!r4)r4="0";
    if(r4[0]<'0'||r4[0]>'9'||r4[1]){*rc=98;return;}
    nma_r4_select((unsigned)(r4[0]-'0'));
    printf("[R4_POLICY] variant=%s\n",r4);
    const char *r5=getenv("NMA_R5");
    if(!r5)r5="0";
    if(r5[0]<'0'||r5[0]>'6'||r5[1]){*rc=98;return;}
    nma_r5_select((unsigned)(r5[0]-'0'));
    if (strcmp(test_name, "r5_wide") == 0) {
        extern int sw_val_run_r5_wide(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r5_wide(&dev,seed,case_id);
    } else if (strcmp(test_name, "r5_fault") == 0) {
        extern int sw_val_run_r5_fault(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r5_fault(&dev,seed,case_id);
    } else if (strcmp(test_name, "r5_weight_model") == 0) {
        extern int sw_val_run_r5_weight_model(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r5_weight_model(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_cache_life") == 0) {
        extern int sw_val_run_r4_cache_life(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_cache_life(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_cpl_full") == 0) {
        extern int sw_val_run_r4_cpl_full(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_cpl_full(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_chain_fault") == 0) {
        extern int sw_val_run_r4_chain_fault(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_chain_fault(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_weight_model") == 0) {
        extern int sw_val_run_r4_weight_model(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_weight_model(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_weight_life") == 0) {
        extern int sw_val_run_r4_weight_life(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_weight_life(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_fusion") == 0) {
        extern int sw_val_run_r4_fusion(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_fusion(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_ln") == 0) {
        extern int sw_val_run_r4_ln(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_ln(&dev,seed,case_id);
    } else if (strcmp(test_name, "r4_weight") == 0) {
        extern int sw_val_run_r4_weight(nma_dev_t *,uint32_t,uint32_t);
        status=sw_val_run_r4_weight(&dev,seed,case_id);
    } else if (strcmp(test_name, "r3_sm") == 0) {
        status=sw_val_run_r3(&dev,seed,case_id);
    } else if (strcmp(test_name, "r2_ln") == 0) {
        status = sw_val_run_r2(&dev,seed,case_id);
    } else if (strcmp(test_name, "smoke") == 0) {
        status = run_smoke(&dev);
    } else if (strcmp(test_name, "cnm_disabled") == 0) {
        status = run_cnm_disabled_check(&dev);
    } else if (strcmp(test_name, "gate1") == 0) {
        status = sw_val_run_gate1(&dev, seed, case_id);
    } else if (strcmp(test_name, "gate2") == 0) {
        status = sw_val_run_gate2(&dev, seed, case_id);
    } else if (strcmp(test_name, "gate3") == 0) {
        status = sw_val_run_gate3(&dev, seed, case_id);
    } else if (strcmp(test_name, "gate4") == 0) {
        status = sw_val_run_gate4(&dev, seed, case_id);
    } else if (strcmp(test_name, "gate5") == 0) {
        status = sw_val_run_gate5(&dev, seed, case_id);
    } else if (strcmp(test_name, "gate6") == 0) {
        status = sw_val_run_gate6(&dev, seed, case_id);
    } else if (strcmp(test_name, "gate7") == 0) {
        status = sw_val_run_gate7(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase4_ops") == 0) {
        status = sw_val_run_phase4_ops(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase8") == 0) {
        status = sw_val_run_phase8(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase10_scan") == 0) {
        status = sw_val_run_phase10_scan(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase21_budget") == 0) {
        status = sw_val_run_phase21_budget(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase21_gemm") == 0) {
        status = sw_val_run_phase21_gemm(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase10") == 0) {
        status = sw_val_run_phase10(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase9") == 0) {
        status = sw_val_run_phase9(&dev, seed, case_id);
    } else if (strcmp(test_name, "phase6_models") == 0) {
        status = sw_val_run_phase6_models(&dev, seed, case_id);
    } else {
        fprintf(stderr, "FAIL: unknown SW_TEST=%s\n", test_name);
        status = 98;
    }

    *rc = status;
}
