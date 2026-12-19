# Software-driven DPI-C + UVM validation Makefile
# Run from dv/system/sw_validation/sim

VCS_HOME ?= /opt/Synopsys/vcs/V-2023.12-SP1
PROFILE ?= feature_full
PROFILE_JSON := ../../../../config/profiles/$(PROFILE).json
profile_value = $(shell python3 -c 'import json; print(json.load(open("$(PROFILE_JSON)"))["parameters"]["$(1)"])')
SPAD_KIB ?= $(shell expr $(call profile_value,SPAD_WORDS_PER_BANK) / 64)
ENABLE_CNM ?= $(call profile_value,ENABLE_CNM)
ENABLE_MATRIX_B_CACHE ?= $(call profile_value,ENABLE_MATRIX_B_CACHE)
DMA_MAX_BURST_BEATS ?= $(call profile_value,DMA_MAX_BURST_BEATS)
SW_TEST ?= smoke
SW_SEED ?= 20261218
SW_CASE ?= 0
RUN_LOG ?= sw_val_$(SW_TEST)_case$(SW_CASE).log

SPAD_WORDS_PER_BANK := $(shell expr $(SPAD_KIB) \* 64)

SW_ROOT := $(abspath ../../../../sw)
SW_TEST_C := $(abspath ../tests/c)
SW_DPI := $(abspath ../dpi)
SW_C_SRCS := \
	$(SW_ROOT)/driver/nma_driver.c \
	$(SW_ROOT)/golden/nma_golden.c \
	$(SW_ROOT)/hal/dpi/nma_hal_dpi.c \
	$(SW_ROOT)/runtime/nma_layout.c \
	$(SW_ROOT)/runtime/nma_spad_alloc.c \
	$(SW_ROOT)/runtime/nma_runtime.c \
	$(SW_ROOT)/operators/nma_ops_matrix.c \
	$(SW_ROOT)/operators/nma_ops_fp.c \
	$(SW_ROOT)/operators/nma_ops_cnn.c \
	$(SW_ROOT)/operators/nma_ops_sfu.c \
	$(SW_ROOT)/operators/nma_ops_kv.c \
	$(SW_ROOT)/operators/nma_ops_transformer.c \
	$(SW_ROOT)/models/nma_model_tiny_gpt2.c \
	$(SW_ROOT)/models/nma_model_tiny_vit.c \
	$(SW_ROOT)/benchmark/nma_cpu_baseline.c \
	$(SW_ROOT)/benchmark/nma_benchmark.c \
	$(SW_DPI)/nma_sw_dpi_bridge.c \
	$(SW_TEST_C)/sw_val_gate1_csr.c \
	$(SW_TEST_C)/sw_val_gate2_dma_spad.c \
	$(SW_TEST_C)/sw_val_gate3_engines.c \
	$(SW_TEST_C)/sw_val_gate4_faults.c \
	$(SW_TEST_C)/sw_val_gate5_rand_ops.c \
	$(SW_TEST_C)/sw_val_gate6_rand_multi.c \
	$(SW_TEST_C)/sw_val_gate7_rand_lifecycle.c \
	$(SW_TEST_C)/sw_val_phase4_ops.c \
	$(SW_TEST_C)/sw_val_phase6_models.c \
	$(SW_TEST_C)/sw_val_phase8.c

SW_CFLAGS := -std=c11 -O2 -Wall -Wextra -I$(SW_ROOT)/include -I$(SW_ROOT)/hal/dpi -I$(SW_TEST_C)

VCS_SW := $(VCS_HOME)/bin/vcs -full64 -sverilog -ntb_opts uvm-1.2 -debug_access+all -kdb \
	-timescale=1ns/1ns +define+VCS \
	+define+AI_SPAD_WORDS_PER_BANK=$(SPAD_WORDS_PER_BANK) \
	+define+AI_ENABLE_CNM=$(ENABLE_CNM) \
	+define+AI_ENABLE_MATRIX_B_CACHE=$(ENABLE_MATRIX_B_CACHE) \
	+define+AI_DMA_MAX_BURST_BEATS=$(DMA_MAX_BURST_BEATS) \
	-CFLAGS "$(SW_CFLAGS)"

.PHONY: sw_val_compile sw_val_run sw_val_smoke sw_val_cnm_disabled sw_val_phase4_ops clean

sw_val_compile:
	rm -rf simv_sw_val simv_sw_val.daidir csrc
	$(VCS_SW) -top tb_ai_accel_uvm -f sw_validation.f $(SW_C_SRCS) -o simv_sw_val -l sw_val_compile.log

sw_val_run: sw_val_compile
	./simv_sw_val +UVM_TESTNAME=nma_sw_validation_test +SW_TEST=$(SW_TEST) +SW_SEED=$(SW_SEED) +SW_CASE=$(SW_CASE) +ntb_random_seed=$(SW_SEED) -l $(RUN_LOG)
	@grep -Fq '[SW_VAL_PASS]' $(RUN_LOG)
	@grep -q '\*\* Report counts by severity' $(RUN_LOG) || { echo "ERROR: UVM report summary missing"; exit 1; }
	@! grep -Eq 'UVM_(WARNING|ERROR|FATAL)[[:space:]]*:[[:space:]]*[1-9][0-9]*' $(RUN_LOG) || { echo "ERROR: UVM warning/error/fatal nonzero in $(RUN_LOG)"; exit 1; }

sw_val_smoke:
	$(MAKE) sw_val_run SW_TEST=smoke SW_CASE=0

sw_val_cnm_disabled:
	$(MAKE) sw_val_run PROFILE=asic_product SW_TEST=cnm_disabled SW_CASE=0

sw_val_phase4_ops:
	$(MAKE) sw_val_run SW_TEST=phase4_ops SW_CASE=0

sw_val_phase6_models:
	$(MAKE) sw_val_run SW_TEST=phase6_models SW_CASE=0

# Unique output paths preserve pre-/post-fix evidence.
PHASE_OUT ?= /tmp/nmaforge_v111_$(shell date +%Y%m%d_%H%M%S)
.PHONY: sw_val_phase8 sw_val_phase9
sw_val_phase8:
	python3 ../scripts/run_sw_regress.py --profile asic_product --long-task --cov --phase8 --out $(PHASE_OUT)
sw_val_phase9:
	python3 ../scripts/run_sw_regress.py --profile asic_product --long-task --cov --cases phase9:0:$(SW_SEED) phase9:1:$(SW_SEED) --out $(PHASE_OUT)
# Phase 10 keeps the same model seeds and RTL profile across runtime modes.
.PHONY: sw_val_phase10 sw_val_phase10_scan
RUNTIME_PROFILE ?= asic_product
sw_val_phase10:
	python3 ../scripts/run_runtime_ablation.py --profile $(RUNTIME_PROFILE) --out $(PHASE_OUT)
sw_val_phase10_scan:
	python3 ../scripts/run_sw_regress.py --profile $(RUNTIME_PROFILE) --long-task --out $(PHASE_OUT) --cases $(foreach c,0 1 2 3 4 5 6 7 8 9 10 11 12 13,phase10_scan:$(c):$(SW_SEED))

clean:
	rm -rf csrc simv_sw_val* *.log ucli.key *.vpd vc_hdrs.h DVE* novas* *.daidir *.vdb *.key
