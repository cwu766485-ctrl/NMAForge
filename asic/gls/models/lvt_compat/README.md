# Local LVT Compatibility Wrapper Staging Directory

The private LVT-to-RVT functional wrapper (`lvt_func_shim.v`) is symlinked here locally by `check_models.py --stage` and is excluded from git.
Note: This wrapper is valid for zero-delay functional GLS only; true LVT timing arcs require the foundry LVT Verilog model.
