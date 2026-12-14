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

generated_probe = invoke("--json", "--check", "--generated-nodes", "10000",
                         "examples/identity.fw")
assert generated_probe.returncode == 0, generated_probe.stderr
generated_nodes = json.loads(generated_probe.stdout)["resources"]["generated_core_nodes"]
exact_generated = invoke("--json", "--check", "--generated-nodes",
                         str(generated_nodes), "examples/identity.fw")
assert exact_generated.returncode == 0, exact_generated.stderr
over_generated = invoke("--json", "--check", "--generated-nodes",
                        str(generated_nodes - 1), "examples/identity.fw")
assert over_generated.returncode == 1
generated_error = json.loads(over_generated.stderr)
assert generated_error["code"] == "E_GENERATED_NODES_LIMIT"
assert generated_error["phase"] == "generated core nodes"
assert generated_error["consumed"] == generated_nodes
assert generated_error["limit"] == generated_nodes - 1

output_probe = invoke("--json", "--check", "--output-bytes", "10000",
                      "examples/identity.fw")
assert output_probe.returncode == 0, output_probe.stderr
output_bytes = len(output_probe.stdout.encode("utf-8"))
exact_output = invoke("--json", "--check", "--output-bytes", str(output_bytes),
                      "examples/identity.fw")
assert exact_output.returncode == 0, exact_output.stderr
over_output = invoke("--json", "--check", "--output-bytes", str(output_bytes - 1),
                     "examples/identity.fw")
assert over_output.returncode == 1
output_error = json.loads(over_output.stderr)
assert output_error["code"] == "E_OUTPUT_BYTES_LIMIT"
assert output_error["phase"] == "output bytes"
assert output_error["consumed"] == output_bytes
assert output_error["limit"] == output_bytes - 1

work_probe = invoke("--json", "--check", "--checker-fuel", "1000000",
                    "--normalization-fuel", "1000000", "examples/identity.fw")
assert work_probe.returncode == 0, work_probe.stderr
work_usage = json.loads(work_probe.stdout)["resources"]
checker_work = work_usage["checker_work"]
normalization_work = work_usage["normalization_work"]
exact_checker = invoke("--json", "--check", "--checker-fuel", str(checker_work),
                       "examples/identity.fw")
assert exact_checker.returncode == 0, exact_checker.stderr
over_checker = invoke("--json", "--check", "--checker-fuel", str(checker_work - 1),
                      "examples/identity.fw")
assert over_checker.returncode == 1
checker_error = json.loads(over_checker.stderr)
assert checker_error["code"] == "E_CHECKER_LIMIT"
assert checker_error["phase"] == "checker work"
assert checker_error["consumed"] == checker_work
assert checker_error["limit"] == checker_work - 1
exact_normalization = invoke("--json", "--check", "--normalization-fuel",
                             str(normalization_work), "examples/identity.fw")
assert exact_normalization.returncode == 0, exact_normalization.stderr
over_normalization = invoke("--json", "--check", "--normalization-fuel",
                            str(normalization_work - 1), "examples/identity.fw")
assert over_normalization.returncode == 1
normalization_error = json.loads(over_normalization.stderr)
assert normalization_error["code"] == "E_NORMALIZATION_LIMIT"
assert normalization_error["phase"] == "normalization/equality work"
assert normalization_error["consumed"] == normalization_work
assert normalization_error["limit"] == normalization_work - 1

module_work_probe = invoke("--json", "--check", "--checker-fuel", "10000000",
                           "--normalization-fuel", "10000000",
                           "examples/modules/main.fw")
assert module_work_probe.returncode == 0, module_work_probe.stderr
module_resources = json.loads(module_work_probe.stdout)["resources"]
assert module_resources["module_visits"] > 1
module_checker_work = module_resources["checker_work"]
exact_module_checker = invoke("--json", "--check", "--checker-fuel",
                              str(module_checker_work), "examples/modules/main.fw")
assert exact_module_checker.returncode == 0, exact_module_checker.stderr
over_module_checker = invoke("--json", "--check", "--checker-fuel",
                             str(module_checker_work - 1), "examples/modules/main.fw")
assert over_module_checker.returncode == 1
module_checker_error = json.loads(over_module_checker.stderr)
assert module_checker_error["code"] == "E_CHECKER_LIMIT"
assert module_checker_error["consumed"] == module_checker_work
module_normalization_work = module_resources["normalization_work"]
exact_module_normalization = invoke("--json", "--check", "--normalization-fuel",
                                    str(module_normalization_work),
                                    "examples/modules/main.fw")
assert exact_module_normalization.returncode == 0, exact_module_normalization.stderr
over_module_normalization = invoke("--json", "--check", "--normalization-fuel",
                                   str(module_normalization_work - 1),
                                   "examples/modules/main.fw")
assert over_module_normalization.returncode == 1
module_normalization_error = json.loads(over_module_normalization.stderr)
assert module_normalization_error["code"] == "E_NORMALIZATION_LIMIT"
assert module_normalization_error["consumed"] == module_normalization_work

checked_resources = json.loads(invoke("--json", "--check",
                                      "examples/identity.fw").stdout)["resources"]
run_record = invoke("--json", "--run", "examples/identity.fw")
assert run_record.returncode == 0, run_record.stderr
run_result = json.loads(run_record.stdout)
assert run_result["resources"]["checker_work"] == checked_resources["checker_work"]
assert run_result["resources"]["normalization_work"] == checked_resources["normalization_work"]
limited_run = invoke("--json", "--run", "--checker-fuel", "0",
                     "examples/identity.fw")
assert limited_run.returncode == 1
limited_run_error = json.loads(limited_run.stderr)
assert limited_run_error["code"] == "E_CHECKER_LIMIT"
assert "result" not in limited_run_error

with tempfile.TemporaryDirectory() as directory:
    directory = Path(directory)
    source = directory / "identity.fw"
    source_text = "(tapp (tlam (A *) (lam (x A) x)) (forall (X *) X))\n"
    source.write_text(source_text, encoding="utf-8")
    byte_count = len(source_text.encode("utf-8"))
    exact_bytes = invoke("--json", "--check", "--source-bytes", str(byte_count), source)
    assert exact_bytes.returncode == 0, exact_bytes.stderr
    max_ocaml_int = (1 << 62) - 1
    large_limit = invoke("--json", "--check", "--source-bytes",
                         str(max_ocaml_int), source)
    assert large_limit.returncode == 0, large_limit.stderr
    over_bytes = invoke("--json", "--check", "--source-bytes", str(byte_count - 1), source)
    assert over_bytes.returncode == 1
    byte_error = json.loads(over_bytes.stderr)
    assert byte_error["code"] == "E_SOURCE_BYTES_LIMIT"
    assert byte_error["phase"] == "source bytes"
    assert byte_error["consumed"] == byte_count and byte_error["limit"] == byte_count - 1

    dependency = directory / "dependency.fw"
    root_module = directory / "root.fw"
    dependency.write_text(
        "(module (def id (forall (A *) (-> A A)) "
        "(tlam (A *) (lam (x A) x))))\n", encoding="utf-8")
    root_text = ('(module (import "dependency.fw") '
                 '(main (let (f (forall (A *) (-> A A)) id) f)))\n')
    root_module.write_text(root_text, encoding="utf-8")
    combined_bytes = len(root_text.encode("utf-8")) + len(dependency.read_bytes())
    exact_module_limits = invoke("--json", "--check", "--module-visits", "2",
                                 "--source-bytes", str(combined_bytes), root_module)
    assert exact_module_limits.returncode == 0, exact_module_limits.stderr
    over_imported_bytes = invoke("--json", "--check", "--module-visits", "2",
                                 "--source-bytes", str(combined_bytes - 1), root_module)
    assert over_imported_bytes.returncode == 1
    imported_byte_error = json.loads(over_imported_bytes.stderr)
    assert imported_byte_error["code"] == "E_SOURCE_BYTES_LIMIT"
    assert imported_byte_error["source"] == str(dependency.resolve())
    assert imported_byte_error["consumed"] == combined_bytes
    over_module_limit = invoke("--json", "--check", "--module-visits", "1", root_module)
    assert over_module_limit.returncode == 1
    module_error = json.loads(over_module_limit.stderr)
    assert module_error["code"] == "E_MODULE_VISITS_LIMIT"
    assert module_error["phase"] == "module visits"
    assert module_error["consumed"] == 2 and module_error["limit"] == 1

    measured = invoke("--json", "--check", "--module-visits", "2",
                      "--substitution-fuel", "1000", root_module)
    assert measured.returncode == 0, measured.stderr
    substitution_nodes = json.loads(measured.stdout)["resources"][
        "surface_substitution_nodes"]
    assert substitution_nodes > 0
    exact_substitution = invoke("--json", "--check", "--module-visits", "2",
                                "--substitution-fuel", str(substitution_nodes), root_module)
    assert exact_substitution.returncode == 0, exact_substitution.stderr
    over_substitution = invoke("--json", "--check", "--module-visits", "2",
                              "--substitution-fuel", str(substitution_nodes - 1), root_module)
    assert over_substitution.returncode == 1
    substitution_error = json.loads(over_substitution.stderr)
    assert substitution_error["code"] == "E_SUBSTITUTION_LIMIT"
    assert substitution_error["phase"] == "surface substitution nodes"
    assert substitution_error["consumed"] == substitution_nodes
    assert substitution_error["limit"] == substitution_nodes - 1

print("CLI JSON, core emission, and compilation resource limits passed.")
