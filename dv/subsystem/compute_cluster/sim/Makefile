# Stand-alone compute-cluster UVM bench (DUT: ai_accel_compute_cluster).
#   make compile            build simv
#   make run TEST=<test>    run one test (default ccl_smoke_test)
#   make smoke              compile + ccl_smoke_test
# Knobs: SEED, CCL_READY_PCT, CCL_LAT_MIN, CCL_LAT_MAX, CCL_SINGLE_GRANT,
#        ENABLE_CNM, ENABLE_MATRIX_B_CACHE (build parameters).
REPO        := $(abspath ../../../..)
RUN_STAMP   := $(shell date +%Y%m%d_%H%M%S)
OUT         ?= $(REPO)/runs/compute_cluster_uvm/build_cnm$(ENABLE_CNM)_bc$(ENABLE_MATRIX_B_CACHE)
VCS         ?= vcs -licwait 1
TEST        ?= ccl_smoke_test
SEED        ?= 1
ENABLE_CNM  ?= 1
ENABLE_MATRIX_B_CACHE ?= 1
# Responder knobs: passed only when set, so tests may choose their own.
KNOBS = $(if $(CCL_READY_PCT),+CCL_READY_PCT=$(CCL_READY_PCT)) \
        $(if $(CCL_LAT_MIN),+CCL_LAT_MIN=$(CCL_LAT_MIN)) \
        $(if $(CCL_LAT_MAX),+CCL_LAT_MAX=$(CCL_LAT_MAX)) \
        $(if $(CCL_SINGLE_GRANT),+CCL_SINGLE_GRANT=$(CCL_SINGLE_GRANT)) \
        $(if $(CCL_LAUNCHES),+CCL_LAUNCHES=$(CCL_LAUNCHES))
COV_METRICS ?= line+cond+fsm+tgl+branch+assert
RUN_DIR     ?= $(REPO)/runs/compute_cluster_uvm/$(TEST)_s$(SEED)_$(RUN_STAMP)

.PHONY: compile run smoke

compile:
	mkdir -p $(OUT)
	cd $(REPO) && $(VCS) -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
		+define+VCS +define+CCL_ENABLE_CNM=$(ENABLE_CNM) \
		+define+CCL_ENABLE_MATRIX_B_CACHE=$(ENABLE_MATRIX_B_CACHE) \
		-assert svaext -cm $(COV_METRICS) -cm_hier dv/subsystem/compute_cluster/sim/ccl_cov.hier \
		-cm_fsmresetfilter dv/subsystem/compute_cluster/sim/ccl_fsm_reset.cfg \
		-Mdir=$(OUT)/csrc -f dv/subsystem/compute_cluster/sim/ccl.f -top tb_ccl_top \
		-o $(OUT)/simv -l $(OUT)/compile.log

run:
	mkdir -p $(RUN_DIR)
	cd $(RUN_DIR) && $(OUT)/simv +UVM_TESTNAME=$(TEST) +ntb_random_seed=$(SEED) \
		$(KNOBS) -cm $(COV_METRICS) -cm_dir $(RUN_DIR)/cov.vdb \
		-l $(RUN_DIR)/run.log
	grep -q "CCL_TEST_PASS" $(RUN_DIR)/run.log

smoke: compile
	$(MAKE) run TEST=ccl_smoke_test

# Regression: smoke, checker self-check and seeded random/stress runs (see regress.sh).
REGRESS_SEEDS ?= 1 2 3 4 5
MIXED_SEEDS ?= 1 2 3 4 5 6 7 8 9 10
.PHONY: regress mutation stim_mutation
regress: compile
	bash regress.sh "$(REPO)" "$(OUT)" "$(RUN_STAMP)" "$(REGRESS_SEEDS)" "$(MIXED_SEEDS)"

mutation: compile
	OUT="$(OUT)" VCS="$(VCS)" bash run_mutations.sh

stim_mutation: compile
	OUT="$(OUT)" bash run_stimulus_mutations.sh
