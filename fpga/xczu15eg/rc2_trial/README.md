# Independent 100 MHz implementation trial

Use the archived RC2 revision `51a28a9ad1a175d5923bc6cc15affbcaaed1bb88`
from `origin/archive/20261222/nmaforge-rc2`. Its Matrix GEMV reduction takes
the accumulator vector explicitly, so a change during the last MAC drain
can update the result even with fixed coordinates. The active software
branch and the deployed RC1b hardware each have separate identities.

From WSL stage an unused native Windows path. The archive verifies the RTL
tree hash and saves the source hashes. Keep the vendor reference private.

```bash
bash fpga/xczu15eg/rc2_trial/stage.sh /mnt/d/Temp/nma_rc2_new
```

From native PowerShell pass a private **working copy** of the reference
XPR with its matching design_1.bd and the installed Vivado batch executable.

```powershell
cd D:\Temp\nma_rc2_new
.\run-once.ps1 -VendorXpr $reference -Vivado $tool
.\run-once.ps1 -VendorXpr $reference -Vivado $tool -Execute
```

The runner refuses an existing attempt or active Vivado process. It uses
one child job and two threads, 128 KiB, ILA on, CNM and B cache off, burst
32, AltSpreadLogic_high placement, Explore physical optimization, Default
routing. The pinned board flow does not enable post-route physical optimization. No incremental
checkpoint or additional timing exception is applied. Monitor CPU, IO,
memory and routing in monitor.jsonl every five minutes, up to 144 checks.
The limit ends monitoring only. A quiet log alone cannot establish a hang.
No automatic rebuild or deployment occurs.

Run `python3 fpga/xczu15eg/rc2_trial/review.py /mnt/d/Temp/nma_rc2_new --watch`
from the repository in a separate terminal to await the exit file for up
to 12 hours. Omit --watch for an immediate check. Exit zero only indicates
readiness for manual review. Inspect final routing, clock definitions,
unconstrained paths, WNS/WHS, TNS/THS, methodology, DRC and all critical
warnings. In particular, review the HPM0 and HP0 AWUSER/ARUSER width
warnings in this build. Preserve failed reports. Do not mix the new XSA
or bitstream with the RC1b package, BSP, ELF or benchmark results.

If the completed route needs a separate AggressiveExplore experiment,
first verify the DCP belongs to this 100 MHz run and is fully routed.
Wait for the main Vivado process to exit. A single optional
`vivado -mode batch -source post_route.tcl -tclargs <routed.dcp> <new-directory>`
writes before/after reports and a separate optimized checkpoint. This
diagnostic has not run. It creates no programming image.
