# Evaluated once so every target of one make call shares the run directory.
RUN_STAMP := $(shell date +%Y%m%d_%H%M%S)
PYTHON ?= python3.12
VCS ?= vcs
SEED ?= 20261013
RANDOM_CASES ?= 10000
OUT_DIR ?= /tmp/nmaforge_bf16_mul_fp32
VECTOR_FILE := $(OUT_DIR)/bf16_mul_fp32_vectors.hex
SIMV := $(OUT_DIR)/simv_bf16_mul_fp32
REPO_ROOT := ../../../../../

.PHONY: test vectors compile run fp16-mul-test fp16-mul-vectors fp16-mul-compile fp16-mul-run add-test add-vectors add-compile add-run accum-test accum-vectors accum-compile accum-run add16-test add16-vectors add16-compile add16-run dot-core-test dot-core-compile dot-core-run dot-core-random-test dot-core-random-vectors dot-uvm-test dot-uvm-vectors dot-uvm-compile dot-uvm-run dot-uvm-coverage dot-core-parity-max-test dot-core-parity-max-compile dot-core-parity-max-run
.PHONY: dot-uvm-regress
.PHONY: dot-core-codecov-regress dot-core-codecov-compile
.PHONY: add16-codecov-regress add16-codecov-compile

test: run

vectors:
	mkdir -p $(OUT_DIR)
	$(PYTHON) ../model/generate_mul_vectors.py --seed $(SEED) \
		--random-cases $(RANDOM_CASES) --output $(VECTOR_FILE)

compile: vectors
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-top tb_ai_bf16_mul_fp32 $(REPO_ROOT)rtl/compute/fp/ai_bf16_mul_fp32.v \
		../tb/tb_ai_bf16_mul_fp32.sv -o $(SIMV) -l $(OUT_DIR)/compile.log

run: compile
	$(SIMV) +VECTORS=$(VECTOR_FILE) -l $(OUT_DIR)/run.log

# Standalone FP16 multiply. Finite FP16 products are exact in FP32; special
# values are checked against the independent integer/Fraction reference.
FP16_MUL_OUT_DIR ?= /tmp/nmaforge_fp16_mul_fp32
FP16_MUL_VECTOR_FILE := $(FP16_MUL_OUT_DIR)/fp16_mul_fp32_vectors.hex
FP16_MUL_SIMV := $(FP16_MUL_OUT_DIR)/simv_fp16_mul_fp32

fp16-mul-test: fp16-mul-run

fp16-mul-vectors:
	mkdir -p $(FP16_MUL_OUT_DIR)
	$(PYTHON) ../model/generate_fp16_mul_vectors.py --seed $(SEED) \
		--random-cases $(RANDOM_CASES) --output $(FP16_MUL_VECTOR_FILE)

fp16-mul-compile: fp16-mul-vectors
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-top tb_ai_fp16_mul_fp32 $(REPO_ROOT)rtl/compute/fp/ai_fp16_mul_fp32.v \
		../tb/tb_ai_fp16_mul_fp32.sv -o $(FP16_MUL_SIMV) \
		-l $(FP16_MUL_OUT_DIR)/compile.log

fp16-mul-run: fp16-mul-compile
	$(FP16_MUL_SIMV) +VECTORS=$(FP16_MUL_VECTOR_FILE) \
		-l $(FP16_MUL_OUT_DIR)/run.log

# Independent FP32 add block target; default targets above remain BF16 multiply.
ADD_OUT_DIR ?= /tmp/nmaforge_fp32_add
ADD_VECTOR_FILE := $(ADD_OUT_DIR)/fp32_add_vectors.hex
ADD_SIMV := $(ADD_OUT_DIR)/simv_fp32_add

add-test: add-run

add-vectors:
	mkdir -p $(ADD_OUT_DIR)
	$(PYTHON) ../model/generate_fp32_add_vectors.py --seed $(SEED) \
		--random-cases $(RANDOM_CASES) --output $(ADD_VECTOR_FILE)

add-compile: add-vectors
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-top tb_ai_fp32_add $(REPO_ROOT)rtl/compute/fp/ai_fp32_add.v \
		../tb/tb_ai_fp32_add.sv -o $(ADD_SIMV) -l $(ADD_OUT_DIR)/compile.log

add-run: add-compile
	$(ADD_SIMV) +VECTORS=$(ADD_VECTOR_FILE) -l $(ADD_OUT_DIR)/run.log

# Sequential non-fused FP32 accumulator wrapper block.
ACCUM_OUT_DIR ?= /tmp/nmaforge_fp32_accumulator
ACCUM_VECTOR_FILE := $(ACCUM_OUT_DIR)/fp32_accumulator_vectors.hex
ACCUM_SIMV := $(ACCUM_OUT_DIR)/simv_fp32_accumulator

accum-test: accum-run

accum-vectors:
	mkdir -p $(ACCUM_OUT_DIR)
	$(PYTHON) ../model/generate_fp32_accumulator_vectors.py --seed $(SEED) \
		--random-cases $(RANDOM_CASES) --output $(ACCUM_VECTOR_FILE)

accum-compile: accum-vectors
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-assert svaext \
		-top tb_ai_fp32_accumulator $(REPO_ROOT)rtl/compute/fp/ai_fp32_add.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_accumulator.v \
		../assertions/ai_fp32_accumulator_sva.sv \
		../tb/tb_ai_fp32_accumulator.sv -o $(ACCUM_SIMV) -l $(ACCUM_OUT_DIR)/compile.log

accum-run: accum-compile
	$(ACCUM_SIMV) +VECTORS=$(ACCUM_VECTOR_FILE) -l $(ACCUM_OUT_DIR)/run.log

# Independent BF16/FP16 add/sub arithmetic block.
ADD16_OUT_DIR ?= /tmp/nmaforge_fp16_bf16_addsub
ADD16_VECTOR_FILE := $(ADD16_OUT_DIR)/fp16_bf16_addsub_vectors.hex
ADD16_SIMV := $(ADD16_OUT_DIR)/simv_fp16_bf16_addsub
ADD16_CODECOV_OUT ?= /tmp/nmaforge_fp16_bf16_addsub_codecov_$(RUN_STAMP)
ADD16_CODECOV_SEEDS ?= 20261021 20261022 20261023
ADD16_CODECOV_SIMV := $(ADD16_CODECOV_OUT)/simv_fp16_bf16_addsub
ADD16_CODECOV_METRICS := line+cond+fsm+branch

add16-test: add16-run

add16-vectors:
	mkdir -p $(ADD16_OUT_DIR)
	$(PYTHON) ../model/generate_add16_vectors.py --seed $(SEED) \
		--random-cases $(RANDOM_CASES) --output $(ADD16_VECTOR_FILE)

add16-compile: add16-vectors
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-top tb_ai_fp16_bf16_addsub $(REPO_ROOT)rtl/compute/fp/ai_fp16_bf16_addsub.v \
		../tb/tb_ai_fp16_bf16_addsub.sv -o $(ADD16_SIMV) -l $(ADD16_OUT_DIR)/compile.log

add16-run: add16-compile
	$(ADD16_SIMV) +VECTORS=$(ADD16_VECTOR_FILE) -l $(ADD16_OUT_DIR)/run.log

# Seeded reference-model coverage for the standalone BF16/FP16 add/sub units.
add16-codecov-compile:
	mkdir -p $(ADD16_CODECOV_OUT)/csrc
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-cm $(ADD16_CODECOV_METRICS) -cm_hier ../tb/fp_addsub.cm_hier \
		-cm_dir $(ADD16_CODECOV_OUT)/coverage.vdb \
		-Mdir=$(ADD16_CODECOV_OUT)/csrc -top tb_ai_fp16_bf16_addsub \
		$(REPO_ROOT)rtl/compute/fp/ai_fp16_bf16_addsub.v \
		../tb/tb_ai_fp16_bf16_addsub.sv -o $(ADD16_CODECOV_SIMV) \
		-l $(ADD16_CODECOV_OUT)/compile.log

add16-codecov-regress: add16-codecov-compile
	@set -e; for seed in $(ADD16_CODECOV_SEEDS); do \
		seed_out=$(ADD16_CODECOV_OUT)/seed_$$seed; \
		mkdir -p $$seed_out; \
		$(PYTHON) ../model/generate_add16_vectors.py --seed $$seed \
			--random-cases $(RANDOM_CASES) --output $$seed_out/vectors.hex; \
		$(ADD16_CODECOV_SIMV) +VECTORS=$$seed_out/vectors.hex \
			-cm $(ADD16_CODECOV_METRICS) -cm_dir $(ADD16_CODECOV_OUT)/coverage.vdb \
			-cm_name addsub_seed_$$seed -l $$seed_out/run.log; \
		grep -q '^FP16_BF16_ADDSUB_PASS ' $$seed_out/run.log; \
	done

# Standalone single-channel BF16 dot engine and SPAD transaction model.
DOT_CORE_OUT_DIR ?= /tmp/nmaforge_bf16_dot_fp32_core
DOT_CORE_SIMV := $(DOT_CORE_OUT_DIR)/simv_bf16_dot_fp32_core
DOT_RANDOM_VECTOR_FILE := $(DOT_CORE_OUT_DIR)/bf16_dot_random_vectors.txt
DOT_RANDOM_COUNT ?= 64
DOT_RANDOM_SEED ?= $(SEED)
DOT_CORE_CODECOV_OUT ?= /tmp/nmaforge_bf16_dot_core_codecov_$(RUN_STAMP)
DOT_CORE_CODECOV_SEEDS ?= 20261021 20261022 20261023
DOT_CORE_CODECOV_SIMV := $(DOT_CORE_CODECOV_OUT)/simv_bf16_dot_core
DOT_CORE_CODECOV_METRICS := line+cond+fsm+branch
URG ?= $(shell if command -v urg >/dev/null 2>&1; then command -v urg; elif [ -n "$$VCS_HOME" ] && [ -x "$$VCS_HOME/bin/urg" ]; then printf '%s\n' "$$VCS_HOME/bin/urg"; else printf '%s\n' urg; fi)
DOT_UVM_OUT_DIR ?= /tmp/nmaforge_bf16_dot_uvm
DOT_UVM_SEED_DIR := $(DOT_UVM_OUT_DIR)/seed_$(DOT_RANDOM_SEED)
DOT_UVM_VECTOR_FILE := $(DOT_UVM_SEED_DIR)/mixed_precision_dot_vectors.txt
DOT_UVM_SIMV := $(DOT_UVM_SEED_DIR)/simv_bf16_dot_uvm
DOT_UVM_COV_DB := $(DOT_UVM_SEED_DIR)/coverage.vdb
DOT_UVM_COV_REPORT := $(DOT_UVM_SEED_DIR)/urg_report

dot-core-test: dot-core-run
	$(MAKE) dot-core-parity-max-run

dot-core-compile:
	mkdir -p $(DOT_CORE_OUT_DIR)
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-assert svaext \
		-top tb_ai_bf16_dot_fp32_core $(REPO_ROOT)rtl/compute/fp/ai_bf16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_add.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_accumulator.v \
		$(REPO_ROOT)rtl/compute/fp/ai_mixed_precision_dot_fp32_core.v \
		$(REPO_ROOT)rtl/compute/fp/ai_bf16_dot_fp32_core.v \
		../tb/tb_ai_bf16_dot_fp32_core.sv -o $(DOT_CORE_SIMV) \
		-l $(DOT_CORE_OUT_DIR)/compile.log

dot-core-run: dot-core-compile
	$(DOT_CORE_SIMV) -l $(DOT_CORE_OUT_DIR)/run.log

# Maximum 16-bit length final-A and final-B parity cutoffs with no-reset recovery stress.
DOT_CORE_PARITY_MAX_OUT_DIR ?= /tmp/nmaforge_mixed_dot_fp32_long_parity
DOT_CORE_PARITY_MAX_SIMV := $(DOT_CORE_PARITY_MAX_OUT_DIR)/simv_mixed_dot_fp32_long_parity

dot-core-parity-max-test: dot-core-parity-max-run

dot-core-parity-max-compile:
	mkdir -p $(DOT_CORE_PARITY_MAX_OUT_DIR)
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-top tb_ai_mixed_precision_dot_fp32_max_parity \
		$(REPO_ROOT)rtl/compute/fp/ai_bf16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_add.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_accumulator.v \
		$(REPO_ROOT)rtl/compute/fp/ai_mixed_precision_dot_fp32_core.v \
		../tb/tb_ai_mixed_precision_dot_fp32_max_parity.sv \
		-o $(DOT_CORE_PARITY_MAX_SIMV) \
		-l $(DOT_CORE_PARITY_MAX_OUT_DIR)/compile.log

dot-core-parity-max-run: dot-core-parity-max-compile
	$(DOT_CORE_PARITY_MAX_SIMV) -l $(DOT_CORE_PARITY_MAX_OUT_DIR)/run.log

# Deterministic mixed-format dot throughput baseline plus optional ordered-response latency stress.
DOT_BENCH_OUT_DIR ?= /tmp/nmaforge_mixed_dot_throughput
DOT_BENCH_SIMV := $(DOT_BENCH_OUT_DIR)/simv_mixed_dot_throughput
DOT_BENCH_SEED ?= 20261013
DOT_BENCH_BP_PCT ?= 0
DOT_BENCH_RSP_JITTER_MAX ?= 0

.PHONY: dot-throughput-bench dot-throughput-compile dot-throughput-run dot-throughput-stress
dot-throughput-bench: dot-throughput-run

dot-throughput-compile:
	mkdir -p $(DOT_BENCH_OUT_DIR)
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-top tb_ai_mixed_dot_throughput $(REPO_ROOT)rtl/compute/fp/ai_bf16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_add.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_accumulator.v \
		$(REPO_ROOT)rtl/compute/fp/ai_mixed_precision_dot_fp32_core.v \
		../tb/tb_ai_mixed_dot_throughput.sv -o $(DOT_BENCH_SIMV) \
		-l $(DOT_BENCH_OUT_DIR)/compile.log

dot-throughput-run: dot-throughput-compile
	$(DOT_BENCH_SIMV) +SEED=$(DOT_BENCH_SEED) +BP_PCT=$(DOT_BENCH_BP_PCT) \
		+RSP_JITTER_MAX=$(DOT_BENCH_RSP_JITTER_MAX) \
		-l $(DOT_BENCH_OUT_DIR)/run.log

# Self-checking BF16/FP16 sweeps: both independent read-response latency
# variation and admission backpressure; original fixed-delay mode stays default.
# Requires VCS on the host. No RTL sign-off is implied by these microbenchmarks.
dot-throughput-stress: dot-throughput-compile
	@set -eu; \
	for seed in 20261013 712345; do \
		for profile in 0:0 30:3 60:11; do \
			bp=$${profile%%:*}; jitter=$${profile##*:}; \
			echo "SPAD stress seed=$$seed BP_PCT=$$bp RSP_JITTER_MAX=$$jitter"; \
			log=$(DOT_BENCH_OUT_DIR)/stress_seed_$${seed}_bp_$${bp}_jitter_$${jitter}.log; \
			$(DOT_BENCH_SIMV) +SEED=$$seed +BP_PCT=$$bp \
				+RSP_JITTER_MAX=$$jitter \
				-l $$log; \
			grep -q '^PASS: mixed BF16/FP16 dot unit throughput benchmark' $$log; \
		done; \
	done

dot-core-random-vectors:
	mkdir -p $(DOT_CORE_OUT_DIR)
	$(PYTHON) ../model/generate_bf16_dot_vectors.py --seed $(DOT_RANDOM_SEED) \
		--count $(DOT_RANDOM_COUNT) --output $(DOT_RANDOM_VECTOR_FILE)

dot-core-random-test: dot-core-random-vectors dot-core-compile
	$(DOT_CORE_SIMV) +RANDOM_VECTORS=$(DOT_RANDOM_VECTOR_FILE) \
		+SEED=$(DOT_RANDOM_SEED) -l $(DOT_CORE_OUT_DIR)/random_run.log

# Multi-seed coverage for the backward-compatible BF16 wrapper, in addition
# to the mixed-format core already collected by the UVM environment.
dot-core-codecov-compile:
	mkdir -p $(DOT_CORE_CODECOV_OUT)/csrc
	$(VCS) -full64 -sverilog -debug_access+all -timescale=1ns/1ps \
		-cm $(DOT_CORE_CODECOV_METRICS) \
		-cm_hier ../tb/bf16_dot_core.cm_hier \
		-cm_dir $(DOT_CORE_CODECOV_OUT)/coverage.vdb \
		-Mdir=$(DOT_CORE_CODECOV_OUT)/csrc \
		-top tb_ai_bf16_dot_fp32_core $(REPO_ROOT)rtl/compute/fp/ai_bf16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp16_mul_fp32.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_add.v \
		$(REPO_ROOT)rtl/compute/fp/ai_fp32_accumulator.v \
		$(REPO_ROOT)rtl/compute/fp/ai_mixed_precision_dot_fp32_core.v \
		$(REPO_ROOT)rtl/compute/fp/ai_bf16_dot_fp32_core.v \
		../tb/tb_ai_bf16_dot_fp32_core.sv -o $(DOT_CORE_CODECOV_SIMV) \
		-l $(DOT_CORE_CODECOV_OUT)/compile.log

dot-core-codecov-regress: dot-core-codecov-compile
	@set -e; for seed in $(DOT_CORE_CODECOV_SEEDS); do \
		seed_out=$(DOT_CORE_CODECOV_OUT)/seed_$$seed; \
		mkdir -p $$seed_out; \
		$(PYTHON) ../model/generate_bf16_dot_vectors.py --seed $$seed \
			--count $(DOT_RANDOM_COUNT) --output $$seed_out/vectors.txt; \
		$(DOT_CORE_CODECOV_SIMV) +RANDOM_VECTORS=$$seed_out/vectors.txt \
			+SEED=$$seed -cm $(DOT_CORE_CODECOV_METRICS) \
			-cm_dir $(DOT_CORE_CODECOV_OUT)/coverage.vdb -cm_name bf16_wrapper_seed_$$seed \
			-l $$seed_out/run.log; \
		grep -q 'PASS: BF16 dot core block test' $$seed_out/run.log; \
	done

dot-uvm-test: dot-uvm-coverage

dot-uvm-vectors:
	mkdir -p $(DOT_UVM_SEED_DIR)
	$(PYTHON) ../model/generate_mixed_dot_vectors.py --seed $(DOT_RANDOM_SEED) \
		--count $(DOT_RANDOM_COUNT) --output $(DOT_UVM_VECTOR_FILE)

dot-uvm-compile:
	mkdir -p $(DOT_UVM_SEED_DIR)/csrc
	$(VCS) -full64 -sverilog -ntb_opts uvm-1.2 -debug_access+all \
		-timescale=1ns/1ps -assert svaext -cm line+cond+branch+fsm+assert \
		-cm_hier $(CURDIR)/../uvm/fp_dot_core.cm_hier \
		-cm_dir $(DOT_UVM_COV_DB) \
		-Mdir=$(DOT_UVM_SEED_DIR)/csrc -top tb_ai_bf16_dot_uvm \
		-f ../uvm/ai_bf16_dot_uvm.f -o $(DOT_UVM_SIMV) \
		-l $(DOT_UVM_SEED_DIR)/compile.log

dot-uvm-run: dot-uvm-vectors dot-uvm-compile
	$(DOT_UVM_SIMV) +UVM_TESTNAME=mixed_precision_dot_uvm_test \
		+RANDOM_VECTORS=$(DOT_UVM_VECTOR_FILE) \
		+ntb_random_seed=$(DOT_RANDOM_SEED) -cm line+cond+branch+fsm+assert \
		-cm_dir $(DOT_UVM_COV_DB) -l $(DOT_UVM_SEED_DIR)/run.log
	@grep -q 'Scoreboard PASS:' $(DOT_UVM_SEED_DIR)/run.log || { \
		echo "ERROR: missing UVM scoreboard PASS marker in $(DOT_UVM_SEED_DIR)/run.log"; \
		exit 1; \
	}
	@grep -Eq 'UVM_WARNING[[:space:]]*:[[:space:]]+0' $(DOT_UVM_SEED_DIR)/run.log
	@grep -Eq 'UVM_ERROR[[:space:]]*:[[:space:]]+0' $(DOT_UVM_SEED_DIR)/run.log
	@grep -Eq 'UVM_FATAL[[:space:]]*:[[:space:]]+0' $(DOT_UVM_SEED_DIR)/run.log

dot-uvm-coverage: dot-uvm-run
	$(URG) -full64 -dir $(DOT_UVM_COV_DB) -format text \
		-report $(DOT_UVM_COV_REPORT) -log $(DOT_UVM_SEED_DIR)/urg.log

DOT_UVM_SEEDS ?= 712345 987654
DOT_UVM_MERGED_REPORT := $(DOT_UVM_OUT_DIR)/urg_report_merged
DOT_UVM_COV_DBS := $(foreach seed,$(DOT_UVM_SEEDS),$(DOT_UVM_OUT_DIR)/seed_$(seed)/coverage.vdb)

dot-uvm-regress:
	@set -e; for seed in $(DOT_UVM_SEEDS); do \
		echo "=== Mixed BF16/FP16 dot UVM seed=$$seed ==="; \
		$(MAKE) dot-uvm-run DOT_RANDOM_SEED=$$seed; \
	done
	$(URG) -full64 -dir $(DOT_UVM_COV_DBS) \
		-format text -report $(DOT_UVM_MERGED_REPORT) \
		-log $(DOT_UVM_OUT_DIR)/urg_merged.log
