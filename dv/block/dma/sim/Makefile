VCS ?= vcs
UVM_HOME ?= $(VCS_HOME)/etc/uvm-1.2
UVM_TEST ?= dma_load_ooo_smoke_test
PROFILE ?=
PYTHON ?= python3
DMA_MAX_BURST_BEATS ?= $(if $(filter asic_product,$(PROFILE)),32,$(if $(filter feature_full,$(PROFILE)),16,))
CONFIG_GEN_DIR := $(CURDIR)/.config_gen_$(if $(PROFILE),$(PROFILE),default)
DMA_BURST_FLAGS := $(if $(PROFILE),+define+NMA_USE_BUILD_CONFIG +incdir+$(CONFIG_GEN_DIR),) \
                   $(if $(DMA_MAX_BURST_BEATS),+define+DMA_UVM_MAX_BURST_BEATS=$(DMA_MAX_BURST_BEATS),)
SIMV ?= $(if $(DMA_MAX_BURST_BEATS),simv_dma_uvm_b$(DMA_MAX_BURST_BEATS),simv_dma_uvm)
COV_DIR ?= $(if $(DMA_MAX_BURST_BEATS),simv_dma_uvm_b$(DMA_MAX_BURST_BEATS).vdb,simv_dma_uvm.vdb)
COV_ROOT ?= coverage
SEED ?= 20260813
CM_METRICS ?= line+cond+fsm+tgl+branch+assert
TESTS := dma_load_ooo_smoke_test dma_2d_load_test dma_gather_load_test \
	dma_store_booo_test dma_store_four_booo_test dma_2d_store_test dma_aw_stall_stability_test dma_narrow_load_test \
	dma_4k_load_test dma_4k_edge_load_test dma_short_tail_store_test dma_abort_read_test dma_read_slverr_test dma_spad_error_drain_test dma_write_slverr_test dma_abort_write_test dma_config_error_test dma_backpressure_test dma_random_stress_test
TESTS_32BEAT := dma_32beat_burst_test dma_4k_load_test dma_2d_load_test dma_2d_store_test \
	dma_gather_load_test dma_backpressure_test dma_random_stress_test dma_short_tail_store_test \
	dma_narrow_load_test dma_aw_stall_stability_test dma_config_error_test

# Directed store-side scoreboard: a late SPAD fault must drain earlier B
# responses before done. Not covered by the UVM tests above.
GATE1_OUT ?= $(CURDIR)/$(COV_ROOT)/output_gate1

.PHONY: uvm_compile uvm_run uvm_smoke uvm_regress uvm_regress_32beat uvm_negative_check output_gate1 coverage clean

uvm_compile:
	$(if $(PROFILE),$(PYTHON) ../../../../config/scripts/generate_build_config.py --profile $(PROFILE) $(if $(DMA_MAX_BURST_BEATS),--dma-burst $(DMA_MAX_BURST_BEATS),) --out-dir $(CONFIG_GEN_DIR),)
	$(VCS) -full64 -sverilog -ntb_opts uvm-1.2 -debug_access+all \
		-cm $(CM_METRICS) -cm_dir $(COV_DIR) \
		-timescale=1ns/1ps $(DMA_BURST_FLAGS) -f dma_block_uvm.f -o $(SIMV)

uvm_run: uvm_compile
	./$(SIMV) -cm $(CM_METRICS) -cm_dir $(COV_DIR) -cm_name $(UVM_TEST) \
		+UVM_TESTNAME=$(UVM_TEST) +ntb_random_seed=$(SEED) +UVM_VERBOSITY=UVM_MEDIUM

uvm_smoke:
	$(MAKE) uvm_run UVM_TEST=dma_load_ooo_smoke_test

output_gate1:
	cd ../../../.. && GATE1_OUT=$(GATE1_OUT) bash tools/benchmark/output_dma_gate1/run.sh
	@grep '^OUTPUT_DMA_GATE1_PASS' $(GATE1_OUT)/run.log

uvm_regress: output_gate1
	@set -e; for test in $(TESTS); do \
	  echo "=== DMA UVM $$test ==="; \
	  $(MAKE) uvm_run UVM_TEST=$$test COV_DIR=$(COV_ROOT)/$$test.vdb; \
	done

uvm_regress_32beat:
	@set -e; \
	sha="$$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"; \
	mkdir -p $(COV_ROOT); \
	summary="$(COV_ROOT)/regress_32beat_summary.txt"; \
	echo "DMA_32BEAT_REGRESS_START commit=$$sha profile=asic_product DMA_MAX_BURST_BEATS=32" | tee "$$summary"; \
	for test in $(TESTS_32BEAT); do \
	  echo "=== DMA 32-BEAT UVM $$test ==="; \
	  $(MAKE) uvm_run PROFILE=asic_product DMA_MAX_BURST_BEATS=32 UVM_TEST=$$test COV_DIR=$(COV_ROOT)/b32_$$test.vdb; \
	  echo "PASS test=$$test DMA_MAX_BURST_BEATS=32" >> "$$summary"; \
	done; \
	echo "DMA_32BEAT_REGRESS_PASS commit=$$sha profile=asic_product DMA_MAX_BURST_BEATS=32 tests=$(words $(TESTS_32BEAT))" | tee -a "$$summary"

uvm_negative_check: uvm_compile
	@set +e; ./$(SIMV) -cm $(CM_METRICS) -cm_dir $(COV_DIR) -cm_name negative_checker \
		+UVM_TESTNAME=dma_error_checker_negative_test +ntb_random_seed=$(SEED) \
		+UVM_VERBOSITY=UVM_MEDIUM -l $(COV_ROOT)/negative_checker.log; status=$$?; set -e; \
	grep -q 'DMA_ERROR_ABI' $(COV_ROOT)/negative_checker.log && \
	grep -q 'DMA_NEGATIVE_TEST_DETECTED incorrect observed error code' $(COV_ROOT)/negative_checker.log && \
	grep -q 'CHECKER_EVIDENCE id=DMA-CK-005 attempts=1 failures=1' $(COV_ROOT)/negative_checker.log || \
	{ echo "ERROR: deliberate error-code corruption was not detected (simulation exit=$$status)"; exit 1; }

coverage:
	$(URG) -dir $(COV_ROOT)/*.vdb -report $(COV_ROOT)/report

clean:
	rm -rf csrc $(SIMV) $(SIMV).daidir ucli.key vc_hdrs.h *.log simv* verdiLog DVEfiles coverage .config_gen_*
