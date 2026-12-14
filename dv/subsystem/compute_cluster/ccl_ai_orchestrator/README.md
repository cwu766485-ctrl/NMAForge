# ccl_ai_orchestrator — AI Verification Orchestrator (NMAForge CCL UVM v1.8.1)

Modular verification orchestration pipeline (Python 3.6+ compatible):

- `requirement_parser.py`: Extracts `TPxx` and `REQ-CL-xxx` items from `TESTPLAN_ZH.md`.
- `model_router.py`: Risk-based model routing table (`P0` integrity/mutation -> high-reasoning, `P1` edge/oracle -> medium, `P2` triage -> fast).
- `test_generator.py`: Maps requirements to `make` test targets.
- `regression_analyzer.py`: Parses UVM `run.log` files (`CCL_TEST_PASS`, `CCL_STIM_SUMMARY`, `CCL_MEM_INTEGRITY_SUMMARY`, `CCL_SB_SUMMARY`).
- `mutation_qualifier.py`: Parses `run_mutations.sh` `summary.md` results.
- `evidence_report.py` & `cli.py`: Emits Markdown evidence reports.

```sh
python3 dv/subsystem/compute_cluster/ccl_ai_orchestrator/cli.py \
  --testplan dv/subsystem/compute_cluster/docs/TESTPLAN_ZH.md --dry-run
```
