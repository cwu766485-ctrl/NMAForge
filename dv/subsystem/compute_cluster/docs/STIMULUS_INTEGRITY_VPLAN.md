# NMAForge CCL UVM v1.8.1 — Stimulus Integrity Verification Plan

## 1. Phase Acceptance Criteria

| Phase | Scope | Acceptance Target |
|---|---|---|
| Phase 1 | Command Integrity | 100% Launch field match; 0 missing, 0 duplicate, 0 orphan, 0 engine mismatch, 0 unconsumed intent |
| Phase 2 | Memory & Read Response Integrity | 0 preload CRC32/byte errors; 0 read response data/orphan/order/drop errors |
| Phase 3 | SPAD Transaction Integrity | 0 wire-write vs SPAD image mismatches; 0 invalid `ccl_spad_transaction_t` cycle/engine records |
| Phase 4 | Mutation Qualification (`M01`–`M12`) | **100% Mutation Score** on Mandatory Mutation Set |

## 2. Mandatory Stimulus Mutation Matrix (`ccl_stimulus_mutation_test`)

| ID | Injected Fault | Expected Checker |
|---|---|---|
| `M01` | `src0` / `src1` swapped | `CommandChecker` |
| `M02` | `op` 1-bit flipped | `CommandChecker` |
| `M03` | `shift` 1-bit perturbed | `CommandChecker` |
| `M04` | `dst` address offset (+4) | `CommandChecker` |
| `M05` | `launch_valid` dropped | `CommandChecker` |
| `M06` | `launch_valid` duplicated | `CommandChecker` |
| `M07` | Preload 1-bit flipped | `MemoryChecker` |
| `M08` | Preload byte dropped | `MemoryChecker` |
| `M09` | CNM lane 0/1 swapped | `ResponseChecker` |
| `M10` | Read response data corrupted | `ResponseChecker` |
| `M11` | SPAD write address offset (+4) | `TransactionChecker` |
| `M12` | SPAD write data corrupted | `TransactionChecker` |

## 3. Mutation Score & Survival Triage

$$\text{Mutation Score} = \frac{\text{Killed Mutants}}{\text{Total Applicable Mutants}} \times 100\%$$

Any survived mutant must be triaged against four root causes (no blanket waivers):
1. Checker gap (not covered)
2. Incorrect injection site
3. Fault had no externally observable effect
4. Test stimulus did not trigger the faulted path
