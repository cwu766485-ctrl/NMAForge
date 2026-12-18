# Release Notes — NMAForge V1.10 — ASIC Front-End Final Release

- **Tag**: `nmaforge-v1.10-frontend-final`
- **Branch / Stable Branch**: `nmaforge_v1.10_final_release` / `nmaforge_vfinal_release`
- **Unified RTL**: `7bad77d1` (SHA256 `dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`)
- **Frozen Netlist**: `r17_top_2p5ns_lec_friendly_cg` (`ai_accel_top`, `400 MHz / 2.5 ns`, `28 nm MVT`, `ENABLE_CNM=0`, `ENABLE_MATRIX_B_CACHE=0`, `DMA_MAX_BURST_BEATS=32`, `512 KiB` SPAD)

See [docs/release/RELEASE_NOTES.md](../../docs/release/RELEASE_NOTES.md) and [docs/release/REPRODUCIBILITY.md](../../docs/release/REPRODUCIBILITY.md) for full highlights, verification evidence, and clean-clone reproduction commands.

## Quick Verification Entry Points
```sh
python3 scripts/audit_v110_release.py
make -C dv/subsystem/top_smoke/sim ai_smoke ai_profile_asic_check
make -C dv/subsystem/top_smoke/sim ai_run AI_RANDOM_CASES=20 AI_SEED=12345
make -C dv/subsystem/compute_cluster/sim profile_regress PROFILE=asic_product
make -C dv/block/dma/sim uvm_regress_32beat
make -C dv/block/control/sim uvm_regress
```

## Known Scope
This is a **Pre-Layout ASIC Front-End Final Release** (not tape-out ready). Deferred items `R01`–`R08` are tracked in [docs/verification/WAIVER_REGISTER.md](../../docs/verification/WAIVER_REGISTER.md).
