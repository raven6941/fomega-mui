#!/usr/bin/env python3
import json
import subprocess
import sys
import tempfile
from pathlib import Path


bootstrap = Path(sys.argv[1]).resolve()
root = bootstrap.parent


def invoke(*args):
    return subprocess.run([str(bootstrap), *map(str, args)], cwd=root,
                          text=True, capture_output=True)


help_result = invoke("--help")
assert help_result.returncode == 0
assert "usage:" in help_result.stdout and help_result.stderr == ""


checked = invoke("--expansion-fuel", "1000000", "--trace-expansion",
                 "--check", "--json", "examples/if-true.fw")
assert checked.returncode == 0, checked.stderr
check_result = json.loads(checked.stdout)
assert check_result["status"] == "ok"
assert check_result["mode"] == "check"
assert check_result["expansion_form"] == "if"
assert "type" in check_result and "program" in check_result
assert checked.stderr == ""

ran = invoke("--json", "--fuel", "100", "--weak-head",
             "examples/identity.fw")
assert ran.returncode == 0, ran.stderr
run_result = json.loads(ran.stdout)
assert run_result["status"] == "ok" and run_result["mode"] == "run"
assert "result" in run_result

bad_options = invoke("--json", "--check", "--fuel", "2", "examples/identity.fw")
assert bad_options.returncode == 2
usage_error = json.loads(bad_options.stderr)
assert usage_error["status"] == "error" and usage_error["code"] == "E_USAGE"

bad_program = invoke("--json", "--check", "examples/illtyped-application.fw")
assert bad_program.returncode == 1
type_error = json.loads(bad_program.stderr)
assert type_error["status"] == "error" and type_error["code"] == "E_COMPILE"

exhausted = invoke("--json", "--check", "--expansion-fuel", "12",
                   "examples/modules/bad-syntax-fuel-import.fw")
assert exhausted.returncode == 1
fuel_error = json.loads(exhausted.stderr)
assert fuel_error["code"] == "E_EXPANSION_FUEL"
assert fuel_error["phase"] == "syntax template expansion"
assert fuel_error["consumed"] == 12 and fuel_error["limit"] == 12

for source, flags in [
        ("examples/identity.fw", []),
        ("examples/fold-unfold.fw", []),
        ("examples/typecase.fw", []),
        ("examples/fixpoint.fw", []),
        ("examples/modules/standard-object-syntax.fw", ["--no-legacy-forms"])]:
    emitted = invoke(*flags, "--emit-core", source)
    assert emitted.returncode == 0, emitted.stderr
    core = emitted.stdout.strip()
    assert core and not core.startswith("{")
    with tempfile.TemporaryDirectory() as directory:
        core_path = Path(directory) / "emitted-core.fw"
        core_path.write_text(core + "\n", encoding="utf-8")
        checked = invoke("--json", "--check", str(core_path))
        assert checked.returncode == 0, checked.stderr
        check_record = json.loads(checked.stdout)
        assert check_record["status"] == "ok"

emitted_json = invoke("--json", "--emit-core", "examples/identity.fw")
assert emitted_json.returncode == 0, emitted_json.stderr
emitted_record = json.loads(emitted_json.stdout)
assert emitted_record["mode"] == "emit-core" and "core" in emitted_record
assert "program" not in emitted_record

bad_emit_options = invoke("--emit-core", "--fuel", "10", "examples/identity.fw")
assert bad_emit_options.returncode == 2

print("Composable CLI JSON records and parseable core emission passed.")
