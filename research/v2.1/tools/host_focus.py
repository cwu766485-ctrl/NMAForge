#!/usr/bin/env python3
"""Run the frozen host checks against the exact VCS-compiled Matrix C source."""
import argparse
import csv
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess

from run_host import HEADER, repl

MATRIX_HASH = "dec25ca46eee79b004a8caf79884fa7f82dfbe0f4b161788914599ad6f569668"
MAIN = """int main(void) {
    for (unsigned md = 2; md <= 4; ++md) {
        for (unsigned vit = 0; vit < 2; ++vit) {
            if (md >= 3) full(vit, 20261218, 1, md, 524288, "roll_k64");
            full(vit, 20261218, 1, md, 24576, "roll_k64");
            full(vit, 20261218, 1, md, 32768, "roll_k64");
            if (md >= 3) {
                unsigned highwater = md == 3 ? (vit ? 30836 : 31140) : (vit ? 23668 : 23972);
                full(vit, 20261218, 1, md, highwater, "roll_k64");
                full(vit, 20261218, 1, md, highwater + 4, "roll_k64");
            }
        }
    }
    const unsigned ks[] = {60, 64, 68, 252, 256, 260};
    for (unsigned md = 3; md <= 4; ++md)
        for (unsigned i = 0; i < sizeof(ks) / sizeof(ks[0]); ++i)
            for (unsigned pattern = 0; pattern < 3; ++pattern)
                dot(md, 20, 48, ks[i], pattern);
    fprintf(stderr, "36 independent boundary GEMM checks passed\\n");
    return 0;
}
"""
TRACE = """static unsigned max_c_slots;
static void verify_c_slots(void *opaque, const char *name, uint32_t addr, uint32_t bytes) {
    nma_rt_ctx_t *ctx = opaque;
    if (strcmp(name, "C_accumulator") != 0) return;
    CHECK(bytes && bytes % 1024u == 0);
    CHECK(nma_spad_alloc_contains(&ctx->spad, addr, bytes));
    unsigned slots = bytes / 1024u;
    CHECK(slots <= (ctx->mode == NMA_RT_M4 ? 2u : 1u));
    if (slots > max_c_slots) max_c_slots = slots;
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--memcheck", choices=("asan", "valgrind"), default="asan")
    args = parser.parse_args()
    source = args.snapshot.resolve() / "sw"
    output = args.output.resolve()
    matrix = source / "operators/nma_ops_matrix.c"
    if hashlib.sha256(matrix.read_bytes()).hexdigest() != MATRIX_HASH:
        raise ValueError("Matrix source differs from the audited VCS Roll+K64 candidate")
    output.mkdir(parents=True, exist_ok=False)
    probe = (Path(__file__).parent / "host_probe.c").read_text()
    probe = probe[:probe.index("int main(void)")] + MAIN
    probe = repl(probe, "static void init_probe", TRACE + "static void init_probe")
    probe = repl(probe, "    desc=gemm=acc=max_k=0;", "    rt.trace_map = verify_c_slots;\n    max_c_slots = 0;\n    desc=gemm=acc=max_k=0;")
    probe = repl(probe, "%llu,%llu,%llu,%llu\\n", "%llu,%llu,%llu,%llu,%u\\n")
    probe = repl(probe, "(unsigned long long)rt.stats.ddr_host_bytes_out);",
                 "(unsigned long long)rt.stats.ddr_host_bytes_out, max_c_slots);")
    probe_path = output / "probe.c"
    probe_path.write_text(probe)
    mock = (source / "hal/mock/nma_hal_mock.c").read_text()
    hook = "static void mock_exec_desc(nma_mock_ctx_t *c, const uint32_t d[16])\n{"
    mock_path = output / "mock.c"
    mock_path.write_text(repl(mock, hook, hook + "\n    extern void probe_desc(const uint32_t *); probe_desc(d);"))
    sources = re.findall(r"[\w/]+\.c\b", (source / "Makefile").read_text().split("XILINX_OBJ")[0])
    sources.remove("hal/mock/nma_hal_mock.c")
    exe = output / "host_focus"
    instrumentation = ["-fsanitize=address", "-no-pie"] if args.memcheck == "asan" else []
    command = [os.environ.get("CC", "gcc"), "-std=c11", "-O1", "-g", "-Wall", "-Wextra",
               "-fno-omit-frame-pointer", *instrumentation, "-Iinclude",
               "-Ihal/mock", str(probe_path), *sources, str(mock_path), "-o", str(exe)]
    env = dict(os.environ)
    run_command = [str(exe)]
    if args.memcheck == "asan":
        env["ASAN_OPTIONS"] = "detect_leaks=1"
    else:
        run_command = ["valgrind", "--tool=memcheck", "--leak-check=full",
                       "--show-leak-kinds=all", "--errors-for-leak-kinds=all",
                       "--error-exitcode=86", str(exe)]
    manifest = dict(source=str(matrix), matrix_sha256=MATRIX_HASH, cwd=str(source),
                    compile_command=command, run_command=run_command,
                    memcheck=args.memcheck, status="RUNNING")
    manifest_path = output / "run.json"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
    with (output / "compile.log").open("w") as log:
        compiled = subprocess.run(command, cwd=source, stdout=log, stderr=subprocess.STDOUT)
    manifest["compile_rc"] = compiled.returncode
    if compiled.returncode:
        manifest["status"] = "COMPILE_FAIL"
        manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
        compiled.check_returncode()
    with (output / "stderr.log").open("w") as log:
        result = subprocess.run(run_command, cwd=output, env=env, stdout=subprocess.PIPE,
                                stderr=log, text=True)
    (output / "host.csv").write_text(HEADER + ",max_c_slots\n" + result.stdout)
    manifest["run_rc"] = result.returncode
    manifest["status"] = "REVIEW_REQUIRED" if result.returncode == 0 else "FAIL"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
    result.check_returncode()
    with (output / "host.csv").open() as stream:
        rows = list(csv.DictReader(stream))
    if len(rows) != 24:
        raise ValueError(f"Expected 24 host model trials, found {len(rows)}")
    focus = [row for row in rows if row["total_cap_B"] == "524288"]
    if len(focus) != 4 or any(row["status"] != "PASS" for row in focus):
        raise ValueError("Missing or failed focused host runs")
    highwaters = {("M3", "TinyGPT2"): 31140, ("M3", "TinyViT"): 30836,
                  ("M4", "TinyGPT2"): 23972, ("M4", "TinyViT"): 23668}
    for row in rows:
        key = (row["mode"], row["model"])
        expected = "PASS" if int(row["total_cap_B"]) >= highwaters.get(key, 0) + 4 else "RANGE"
        if row["status"] != expected:
            raise ValueError(f"Unexpected budget admission: {row}")
        if row["status"] == "PASS" and key in highwaters:
            if int(row["abs_peak_B"]) != highwaters[key]:
                raise ValueError(f"Highwater diverges from RTL focus: {row}")
            if int(row["max_c_slots"]) != (2 if row["mode"] == "M4" else 1):
                raise ValueError(f"Unexpected C slot count: {row}")
    manifest["status"] = "PASS"
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"{len(rows)} Host model trials, {sum(row['status'] == 'PASS' for row in rows)} PASS; 36 GEMM checks.")


if __name__ == "__main__":
    main()
