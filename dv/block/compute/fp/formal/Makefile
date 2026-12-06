# Evaluated once so every target of one make call shares the run directory.
RUN_STAMP := $(shell date +%Y%m%d_%H%M%S)
ROOT := ../../../../..
RUN_TAG ?= $(RUN_STAMP)
OUT ?= $(ROOT)/runs/fp_core_formal_$(RUN_TAG)
VCF ?= vcf
FORMAL_PROBE_TIMEOUT ?= 150
FORMAL_TCL := $(abspath run_vcf.tcl)

.PHONY: run read-protection-abort-disposition read-protection-parity-disposition parity-probe parity-reach parity-exclusion parity-cutoff-bound parity-frontier parity-bounded parity-bounded-new-parity-last-compute parity-bounded-final-ready-pair-frontier check-parity-bounded parity-full-domain parity-full-writeback-domain parity-full-cutoff parity-full-accounting check-parity-full-accounting parity-full-index-bound parity-full-response-bound parity-full-accepted-count-bound parity-full-response-assume parity-full-cutoff-assume parity-full-lifecycle-assume parity-full-progress-assume parity-full-progress-control-abstract parity-full-event-cutoff-control-abstract parity-full-progress-compositional-control parity-full-writeback-assume parity-full-frontier-assume parity-full-ready-frontier-assume parity-full-pair-tag-match parity-full-current-pair-tag parity-full-tag-response-bound parity-full-current-pair-tag-control-abstract parity-full-writeback-control-abstract parity-full-writeback-control-lean parity-full-writeback-control-lean-high parity-full-writeback-control-lean-discovery parity-full-writeback-owner parity-full-static-slot-tags parity-full-transition-lemmas parity-full-local-transition-lemmas parity-full-pending-last-compute parity-full-new-parity-last-compute parity-full-final-pair-not-ready-on-parity-response parity-full-final-pair-cover parity-full-final-ready-pair-frontier parity-full-parity-cutoff-last-element parity-full-last-compute-write-transition parity-full-last-compute-write-state parity-2cycle-spad-final-pair parity-2cycle-spad-writeback parity-2cycle-spad-last-compute parity-2cycle-spad-small-final-pair parity-2cycle-spad-small-writeback parity-2cycle-spad-small-last-compute
run:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && $(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(FORMAL_TCL)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 12" "$(OUT)/vc_formal.log" || \
		{ echo "VC Formal assertion-count gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "VC Formal cover-count gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Eq 'No setup issues found|Reset violations[[:space:]]*:[[:space:]]+0' "$(OUT)/vc_formal.log" || \
		{ echo "VC Formal reset-setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Eq 'No setup issues found|Clock violations[[:space:]]*:[[:space:]]+0' "$(OUT)/vc_formal.log" || \
		{ echo "VC Formal clock-setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }

# Prove the R177 accepted-read Protection+Abort cross is structurally excluded
# by the product request gate, without constraining abort or SPAD ready/error.
read-protection-abort-disposition:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_read_protection_abort.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Abort proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Abort vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Abort/Protection reachability cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Abort setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Abort formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Prove Parity response and new accepted-read Protection are exclusive on the
# production core while covering a real outstanding response and free sideband.
read-protection-parity-disposition:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_read_protection_parity_disposition.tcl)" \
		-output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Parity proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Parity vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Parity reachability cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Parity setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Read Protection/Parity formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Diagnostic proof uses the same reset/SPAD contract as run_vcf.tcl, plus
# helper invariants to expose the reason the parity exclusion converges or not.
parity-probe:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_probe.tcl)" -output_log_file vc_formal.log

parity-reach:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_reach.tcl)" -output_log_file vc_formal.log

parity-exclusion:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_exclusion.tcl)" -output_log_file vc_formal.log

parity-cutoff-bound:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_cutoff_bound.tcl)" -output_log_file vc_formal.log

parity-frontier:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_frontier.tcl)" -output_log_file vc_formal.log

# Bounded short-vector proof for parity cutoff, error retirement, and the
# two-outstanding parity-response corner. It complements, but does not replace,
# the unconstrained-length parity exclusion in the canonical formal harness.
parity-bounded:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_bounded.tcl)" -output_log_file vc_formal.log
	$(MAKE) --no-print-directory check-parity-bounded OUT="$(OUT)"

parity-bounded-new-parity-last-compute:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_new_parity_blocks_last_compute \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_bounded.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded new-parity final-compute proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded new-parity final-compute vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded new-parity final-compute setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded new-parity final-compute formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

check-parity-bounded:
	@grep -Fq -- "- # proven       : 5" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded parity assertion gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 5" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded parity vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded parity cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded parity setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-domain:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_domain.tcl)" -output_log_file vc_formal.log

# Isolate the parity-to-ST_WRITE safety property over the full 16-bit length
# domain while retaining the production arithmetic and the legal-input
# assumptions in ai_fp_core_parity_full_formal_top.
parity-full-writeback-domain:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_writeback_excludes_pending_parity \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_domain.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity/writeback proof failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity/writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity/writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity/writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-cutoff:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_cutoff.tcl)" -output_log_file vc_formal.log

parity-full-accounting:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_accounting.tcl)" -output_log_file vc_formal.log
	$(MAKE) --no-print-directory check-parity-full-accounting OUT="$(OUT)"

parity-full-index-bound:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_index_bound.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain request-index bound proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain request-index setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain request-index formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-response-bound:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_response_bound.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain response-index bound proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain response-index setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain response-index formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-accepted-count-bound:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_accepted_count_bound.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain accepted-read bound proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain accepted-read setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain accepted-read formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-response-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_response_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain assumed-response-index proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain assumed-response-index vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain assumed-response-index setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain assumed-response-index formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-cutoff-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_cutoff_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-cutoff lemma proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-cutoff lemma vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-cutoff lemma setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-cutoff lemma formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-lifecycle-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity lifecycle proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity lifecycle vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity lifecycle setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity lifecycle formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-progress-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_parity_progress_stays_before_cutoff \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-progress proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-progress vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-progress setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-progress formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Prove the full-domain progress invariant with arithmetic replaced by constant
# results. Arithmetic outputs are outside the core's request/response, slot,
# cutoff, and FSM control cones; the lifecycle boundary assumptions remain the
# independently-proven constraints in the control-only harness.
parity-full-progress-control-abstract:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_parity_progress_stays_before_cutoff \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_control_abstract.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-progress proof failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-progress proof was vacuous; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-progress setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-progress formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-event-cutoff-control-abstract:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_parity_event_cutoff_not_behind_progress \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_control_abstract.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-event cutoff proof failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-event cutoff proof was vacuous; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-event cutoff setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract full-domain parity-event cutoff formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-progress-compositional-control:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_progress_compose_control.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Compositional control-only full-domain progress proof failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Compositional control-only full-domain progress proof was vacuous; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Compositional control-only full-domain progress setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Compositional control-only full-domain progress formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-writeback-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_writeback_excludes_pending_parity \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity-writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Use transition-local helper assertions to strengthen the parity exclusion
# proof without assuming that parity or ST_WRITE is unreachable.
parity-full-transition-lemmas:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_new_parity_blocks_last_compute,ap_last_compute_does_not_set_parity,ap_writeback_excludes_pending_parity \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 3" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity transition-lemma proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity transition-lemma setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain parity transition-lemma formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-local-transition-lemmas:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_new_parity_blocks_last_compute,ap_last_compute_does_not_set_parity \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain local transition-lemma proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain local transition-lemma vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain local transition-lemma setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain local transition-lemma formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-pending-last-compute:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_pending_parity_blocks_last_compute \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Pending-parity final-compute proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Pending-parity final-compute vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Pending-parity final-compute setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Pending-parity final-compute formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-new-parity-last-compute:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_new_parity_blocks_last_compute \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "New-parity final-compute proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "New-parity final-compute vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "New-parity final-compute setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "New-parity final-compute formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-bounded-final-ready-pair-frontier:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_final_ready_pair_requires_response_frontier \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_bounded.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded final ready-pair frontier proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded final ready-pair frontier vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded final ready-pair frontier setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded final ready-pair frontier formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-final-pair-not-ready-on-parity-response:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_final_pair_not_ready_on_parity_response \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Final-pair ownership proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Final-pair ownership vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Final-pair ownership setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Final-pair ownership formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Diagnostic cover only: a miss or timeout is inconclusive and must not be
# reported as an unreachability proof.
parity-full-final-pair-cover:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_COVERS=cp_final_pair_ready_on_parity_response_small_length,cp_final_pair_ready_on_parity_response_all_lengths \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log; \
		rc=$$?; echo $$rc > vcf_exit_code; \
		if [ $$rc -ne 0 ] && [ $$rc -ne 124 ]; then exit $$rc; fi
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Final-pair reachability cover setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Final-pair reachability cover formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }
	@if grep -Fq "cp_final_pair_ready_on_parity_response_all_lengths  uncoverable" "$(OUT)/vc_formal.log"; then \
		echo "FINAL_PAIR_PARITY_OVERLAP_PROVEN_UNCOVERABLE_UNDER_HARNESS_ASSUMPTIONS; inspect $(OUT)/vc_formal.log"; \
	elif grep -Fq "cp_final_pair_ready_on_parity_response_all_lengths  covered:" "$(OUT)/vc_formal.log"; then \
		echo "FINAL_PAIR_PARITY_OVERLAP_REACHED; inspect trace/report in $(OUT)/vc_formal.log"; \
	elif [ -f "$(OUT)/vcf_exit_code" ] && [ "$$(cat "$(OUT)/vcf_exit_code")" -eq 124 ]; then \
		echo "FINAL_PAIR_ALL_LENGTHS_COVER_TIMED_OUT; inconclusive, not unreachability proof"; \
	else \
		echo "FINAL_PAIR_PARITY_COVER_NOT_CLASSIFIED; inspect $(OUT)/vc_formal.log"; exit 1; \
	fi

# A final ready pair can only exist after both operands' last packed words
# have retired; prove this local frontier fact before composing parity safety.
parity-full-final-ready-pair-frontier:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_final_ready_pair_requires_response_frontier \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Final ready-pair frontier proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Final ready-pair frontier vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Final ready-pair frontier setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Final ready-pair frontier formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# The real top-level SPAD returns each accepted scalar read exactly two clocks
# later. This focused proof uses that integration contract rather than the
# block harness's arbitrary response delay; it does not replace latency-random
# simulation or the unconstrained-latency formal target.
parity-2cycle-spad-final-pair:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_final_pair_not_ready_on_parity_response \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_2cycle_spad.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD final-pair parity proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD final-pair parity vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD final-pair parity setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD final-pair parity formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-2cycle-spad-writeback:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_writeback_excludes_pending_parity \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_2cycle_spad.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD parity writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD parity writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD parity writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD parity writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-2cycle-spad-last-compute:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_new_parity_blocks_last_compute \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_2cycle_spad.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD last-compute parity proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD last-compute parity vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD last-compute parity setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "2-cycle-SPAD last-compute parity formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-2cycle-spad-small-final-pair:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_final_pair_not_ready_on_parity_response \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_2cycle_spad_small.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD final-pair proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD final-pair vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD final-pair setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD final-pair formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-2cycle-spad-small-writeback:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_writeback_excludes_pending_parity \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_2cycle_spad_small.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD parity writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD parity writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD parity writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD parity writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-2cycle-spad-small-last-compute:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_new_parity_blocks_last_compute \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_2cycle_spad_small.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD last-compute parity proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD last-compute parity vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD last-compute parity setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Bounded 2-cycle-SPAD last-compute parity formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-parity-cutoff-last-element:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_parity_cutoff_not_after_last_element \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Parity-cutoff/final-element proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Parity-cutoff/final-element vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Parity-cutoff/final-element setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Parity-cutoff/final-element formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-last-compute-write-transition:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_last_compute_enters_write_without_parity \
		timeout --kill-after=5s 120s \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-transition proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-transition vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-transition setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-transition formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-last-compute-write-state:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_last_compute_enters_write_state \
		timeout --kill-after=5s 120s \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-state proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-state vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-state setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain final-compute/write-state formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-frontier-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_compute_within_returned_pair_frontier \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain compute-frontier proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain compute-frontier vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain compute-frontier setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain compute-frontier formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-ready-frontier-assume:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_ready_pair_within_returned_frontier \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain ready-pair frontier proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain ready-pair frontier vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain ready-pair frontier setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain ready-pair frontier formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-pair-tag-match:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_pair0_ready_tags_match,ap_pair1_ready_tags_match \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-slot tag proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-slot tag vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-slot tag setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-slot tag formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-current-pair-tag:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_ready_pair_tag_matches_current_element \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain current-element pair-tag proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain current-element pair-tag vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain current-element pair-tag setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain current-element pair-tag formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-tag-response-bound:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_ready_pair_tag_precedes_response_cursor \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_assume.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-tag response-bound proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-tag response-bound vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-tag response-bound setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain pair-tag response-bound formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-current-pair-tag-control-abstract:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_ready_pair_tag_matches_current_element \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_control_abstract.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract current-pair-tag proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract current-pair-tag vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract current-pair-tag setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract current-pair-tag formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Full-16-bit-length parity/writeback control proof with arithmetic stubs.
# This isolated target does not alter the canonical proof or existing targets.
parity-full-writeback-control-abstract:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_writeback_control_abstract.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract parity/writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract parity/writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract parity cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract parity/writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract parity/writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Same full-domain control property and proved helper assumptions as the
# lifecycle wrapper, but without its unrelated ghost packed-word tags.
parity-full-writeback-control-lean:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_writeback_control_lean.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Lean control-abstract parity/writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Lean control-abstract parity/writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Lean control-abstract parity cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Lean control-abstract parity/writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Lean control-abstract parity/writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Same lean property/environment with VC Formal's documented high-effort recipe.
parity-full-writeback-control-lean-high:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_writeback_control_lean_high.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "High-effort lean parity/writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "High-effort lean parity/writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "High-effort lean parity cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "High-effort lean parity/writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "High-effort lean parity/writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

# Same lean property/environment using VC Formal's discovery effort.
parity-full-writeback-control-lean-discovery:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_writeback_control_lean_discovery.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Discovery lean parity/writeback proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Discovery lean parity/writeback vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Discovery lean parity cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Discovery lean parity/writeback setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Discovery lean parity/writeback formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-writeback-owner:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_writeback_owner.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Writeback FSM-owner proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Writeback FSM-owner vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # covered      : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Writeback FSM-owner reachability cover gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Writeback FSM-owner setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Writeback FSM-owner formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

parity-full-static-slot-tags:
	mkdir -p "$(OUT)"
	cd "$(OUT)" && PARITY_FORMAL_PROPERTIES=ap_ready_slot0_tag_matches_element,ap_ready_slot1_tag_matches_element \
		timeout --kill-after=5s "$(FORMAL_PROBE_TIMEOUT)s" \
		$(VCF) -fmode FPV -batch -no_restore -lic_wait 1 \
		-f "$(abspath run_parity_full_lifecycle_control_abstract.tcl)" -output_log_file vc_formal.log
	@grep -Fq -- "- # proven       : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract static slot-tag proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq -- "- # non_vacuous  : 2" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract static slot-tag vacuity gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract static slot-tag setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Control-abstract static slot-tag formal error found; inspect $(OUT)/vc_formal.log"; exit 1; }

check-parity-full-accounting:
	@grep -Fq -- "- # proven       : 1" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain accounting proof gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@grep -Fq "No setup issues found" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain accounting setup gate failed; inspect $(OUT)/vc_formal.log"; exit 1; }
	@! grep -Eq "Cross-module reference resolution error|Error-\[|ERROR" "$(OUT)/vc_formal.log" || \
		{ echo "Full-domain accounting elaboration/proof error found; inspect $(OUT)/vc_formal.log"; exit 1; }
