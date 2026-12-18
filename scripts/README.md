# `scripts/` — Release Audit & Utility Scripts

This directory contains top-level release-integrity and repository-maintenance utilities.

## Contents

- [audit_v110_release.py](audit_v110_release.py) — Automated V1.10 release audit script. Verifies:
  1. Live `rtl/` + `asic/syn/rtl/ai_*_asic.v` SHA256 equals the frozen `7bad77d1` synthesis baseline (`dc492e3c00f649871e30808ae96f8650fc93ea3ba836272ac02af421936d413c`).
  2. `config/nma_build_config.json` and `config/profiles/asic_product.json` match the frozen 400 MHz `asic_product` baseline.
  3. All five RTL source lists (`dv/spyglass/a8_rtl.f`, `dv/subsystem/top_smoke/sim/ai_accel.f`, `dv/uvm/sim/ai_accel_uvm.f`, and both FPGA `ai_accel_rtl.tcl` files) are synchronized.
  4. All required V1.10 deliverables exist and are non-empty.
  5. Zero foundry cell/library names, host-specific paths, or private/generated artifacts are present in tracked files.

## Usage

```sh
python3 scripts/audit_v110_release.py
```
