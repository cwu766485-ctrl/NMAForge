"""Rebuild each successful phase from its recorded source snapshot and VCS argv."""
import argparse
import csv
import hashlib
import json
import shlex
import shutil
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("bundle", type=Path)
parser.add_argument("out", type=Path)
parser.add_argument("tags", nargs="+")
parser.add_argument("--check", action="store_true")
args = parser.parse_args()
bundle, out = args.bundle.resolve(), args.out.resolve()
with (bundle / "compile_source_hashes.csv").open() as f:
    manifest = list(csv.DictReader(f))

for tag in args.tags:
    source = bundle / "compile_snapshots" / tag
    records = [r for r in manifest if r["build"] == tag]
    assert records, tag
    for r in records:
        assert hashlib.sha256((bundle / r["snapshot"]).read_bytes()).hexdigest() == r["sha256"], r["snapshot"]
    cmd = json.loads((source / "compile_command.json").read_text())
    original_build = Path(cmd[cmd.index("-o") + 1]).parent.parent
    original_out = original_build.parent
    original_wt = original_out / "worktree"
    snapshot = out / "source_replay" / tag
    cwd = snapshot / "dv/system/sw_validation/sim"
    dst = out / tag
    kind = tag.rsplit("_", 1)[1]
    # Absolute paths from the recorded source list point to the source snapshot.
    def remap(value):
        return (value.replace(str(original_wt), str(snapshot))
                     .replace(str(original_build / "overlay"), str(snapshot / "overlay"))
                     .replace(str(original_build / kind), str(dst / kind)))
    rebuilt = [remap(x) for x in cmd]
    old_list = Path(cmd[cmd.index("-f") + 1])
    row = next(r for r in records if Path(r["actual_path"]) == old_list)
    list_text = remap((bundle / row["snapshot"]).read_text())
    filelist = Path(rebuilt[rebuilt.index("-f") + 1])
    if args.check:
        def verify(path, directory=False):
            relative = path.resolve().relative_to(snapshot)
            if directory:
                assert (source / relative).is_dir(), relative
            else:
                assert (source / relative).is_file(), relative
        for line in list_text.splitlines():
            line = line.strip()
            if not line or line.startswith(("#", "//")):
                continue
            if line.startswith("+incdir+"):
                verify(cwd / line[8:], True)
            elif not line.startswith(("+", "-")):
                verify(cwd / line)
        for elem in rebuilt:
            if elem.endswith(".c"):
                verify(Path(elem))
        for elem in shlex.split(rebuilt[rebuilt.index("-CFLAGS") + 1]):
            if elem.startswith("-I"):
                verify(Path(elem[2:]), True)
        print(tag, "snapshot/argv verified", len(records), flush=True)
        continue
    shutil.copytree(source, snapshot)
    cwd.mkdir(parents=True, exist_ok=True)
    (dst / kind).mkdir(parents=True)
    filelist.write_text(list_text)
    (dst / kind / "compile_command.json").write_text(json.dumps(rebuilt, indent=2))
    with (dst / kind / "compile_stdout.log").open("w") as log:
        subprocess.run(rebuilt, cwd=cwd, stdout=log, stderr=subprocess.STDOUT, check=True)
    assert (dst / kind / "simv_sw_val").is_file(), tag
    print(tag, "compiled", flush=True)
