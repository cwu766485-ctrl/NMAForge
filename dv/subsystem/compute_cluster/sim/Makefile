# Stand-alone compute-cluster UVM bench (DUT: ai_accel_compute_cluster).
#   make compile            build simv
#   make run TEST=<test>    run one test (default ccl_smoke_test)
#   make smoke              compile + ccl_smoke_test
# Knobs: SEED, CCL_READY_PCT, CCL_LAT_MIN, CCL_LAT_MAX, CCL_SINGLE_GRANT,
#        ENABLE_CNM, ENABLE_MATRIX_B_CACHE (build parameters).
REPO        := $(abspath ../../../..)
RUN_STAMP   := $(shell date +%Y%m%d_%H%M%S)
PROFILE     ?=
PYTHON      ?= python3
ifeq ($(PROFILE),asic_product)
  ENABLE_CNM := 0
  ENABLE_MATRIX_B_CACHE := 0
else ifeq ($(PROFILE),feature_full)
  ENABLE_CNM := 1
  ENABLE_MATRIX_B_CACHE := 1
endif
ENABLE_CNM  ?= 1
ENABLE_MATRIX_B_CACHE ?= 1
OUT         ?= $(REPO)/runs/compute_cluster_uvm/$(if $(PROFILE),build_$(PROFILE),build_cnm$(ENABLE_CNM)_bc$(ENABLE_MATRIX_B_CACHE))
CONFIG_DIR  := $(OUT)/config_gen
CONFIG_FLAGS := $(if $(PROFILE),+define+NMA_USE_BUILD_CONFIG +incdir+$(CONFIG_DIR),)
VCS         ?= vcs -licwait 1
TEST        ?= ccl_smoke_test
SEED        ?= 1
# Responder knobs: passed only when set, so tests may choose their own.
KNOBS = $(if $(CCL_READY_PCT),+CCL_READY_PCT=$(CCL_READY_PCT)) \
        $(if $(CCL_LAT_MIN),+CCL_LAT_MIN=$(CCL_LAT_MIN)) \
        $(if $(CCL_LAT_MAX),+CCL_LAT_MAX=$(CCL_LAT_MAX)) \
        $(if $(CCL_SINGLE_GRANT),+CCL_SINGLE_GRANT=$(CCL_SINGLE_GRANT)) \
        $(if $(CCL_LAUNCHES),+CCL_LAUNCHES=$(CCL_LAUNCHES))
COV_METRICS ?= line+cond+fsm+tgl+branch+assert
RUN_DIR     ?= $(REPO)/runs/compute_cluster_uvm/$(if $(PROFILE),$(PROFILE)_,)$(TEST)_s$(SEED)_$(RUN_STAMP)
PROFILE_TESTS ?= ccl_smoke_test ccl_random_test ccl_opcode_test ccl_mixed_test ccl_config_test ccl_boundary2_test ccl_same_done_test ccl_v181_edge_test

.PHONY: compile run smoke profile_regress

compile:
	mkdir -p $(OUT)
	$(if $(PROFILE),cd $(REPO) && $(PYTHON) config/scripts/generate_build_config.py --profile $(PROFILE) --out-dir $(CONFIG_DIR),)
	cd $(REPO) && $(VCS) -full64 -sverilog -ntb_opts uvm-1.2 -timescale=1ns/1ps \
		+define+VCS +define+CCL_ENABLE_CNM=$(ENABLE_CNM) \
		+define+CCL_ENABLE_MATRIX_B_CACHE=$(ENABLE_MATRIX_B_CACHE) $(CONFIG_FLAGS) \
		-assert svaext -cm $(COV_METRICS) -cm_hier dv/subsystem/compute_cluster/sim/ccl_cov.hier \
		-cm_fsmresetfilter dv/subsystem/compute_cluster/sim/ccl_fsm_reset.cfg \
		-Mdir=$(OUT)/csrc -f dv/subsystem/compute_cluster/sim/ccl.f -top tb_ccl_top \
		-o $(OUT)/simv -l $(OUT)/compile.log

profile_regress: compile
	@set -e; \
	prof="$(if $(PROFILE),$(PROFILE),custom_cnm$(ENABLE_CNM)_bc$(ENABLE_MATRIX_B_CACHE))"; \
	sha="$$(git -C $(REPO) rev-parse --short HEAD 2>/dev/null || echo unknown)"; \
	rdir="$(REPO)/runs/compute_cluster_uvm/profile_$${prof}_$(RUN_STAMP)"; \
	mkdir -p "$$rdir"; \
	summary="$$rdir/summary.txt"; \
	echo "PROFILE_REGRESS_START commit=$$sha profile=$$prof ENABLE_CNM=$(ENABLE_CNM) ENABLE_MATRIX_B_CACHE=$(ENABLE_MATRIX_B_CACHE)" | tee "$$summary"; \
	for t in $(PROFILE_TESTS); do \
	  echo "=== CCL PROFILE=$$prof TEST=$$t ==="; \
	  $(MAKE) --no-print-directory run TEST=$$t SEED=1 PROFILE=$(PROFILE) ENABLE_CNM=$(ENABLE_CNM) ENABLE_MATRIX_B_CACHE=$(ENABLE_MATRIX_B_CACHE) OUT=$(OUT) RUN_DIR="$$rdir/$$t"; \
	  echo "PASS test=$$t profile=$$prof" >> "$$summary"; \
	done; \
	echo "CCL_PROFILE_REGRESS_PASS commit=$$sha profile=$$prof ENABLE_CNM=$(ENABLE_CNM) ENABLE_MATRIX_B_CACHE=$(ENABLE_MATRIX_B_CACHE) tests=$(words $(PROFILE_TESTS)) summary=$$summary" | tee -a "$$summary"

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
