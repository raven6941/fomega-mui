#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
tmp=$(mktemp -d)
generated_index_source=$(mktemp "$root/examples/.native-index-limit-ci.XXXXXX.fw")
generated_text_source=$(mktemp "$root/examples/.native-text-slice-ci.XXXXXX.fw")
module_graph_tmp=
cleanup() {
  rm -rf "$tmp"
  if [ -n "$module_graph_tmp" ]; then rm -rf "$module_graph_tmp"; fi
  rm -f "$generated_index_source"
  rm -f "$generated_text_source"
}
trap cleanup EXIT HUP INT TERM

python3 "$root/tests/test_cli_json.py" "$root/bootstrap"

# S-expression constructors and their eliminator are ordinary object-language
# definitions; the demo checks all three cases and rejects mismatched cases.
"$root/bootstrap" --check "$root/examples/sexp-constructors.fw" \
  >"$tmp/sexp-constructors-check.out"
"$root/bootstrap" --json --run "$root/examples/sexp-constructors.fw" \
  >"$tmp/sexp-constructors.json"
python3 - "$tmp/sexp-constructors.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    result = json.load(stream)["result"]
expected = "(Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))"
if result != expected:
    raise SystemExit(f"S-expression constructor checks returned {result!r}")
PY
"$root/bootstrap" --check "$root/examples/sexp-file-composition.fw" \
  >"$tmp/sexp-file-composition-check.out"
"$root/bootstrap" --check "$root/examples/sexp-diagnostic-values.fw" \
  >"$tmp/sexp-diagnostic-values-check.out"
"$root/bootstrap" --json --run "$root/examples/sexp-diagnostic-values.fw" \
  >"$tmp/sexp-diagnostic-values.json"
python3 - "$tmp/sexp-diagnostic-values.json" <<'PY'
import json
import sys

with open(sys.argv[1], encoding="utf-8") as stream:
    result = json.load(stream)["result"]
expected = "(Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))"
if result != expected:
    raise SystemExit(f"S-expression diagnostic checks returned {result!r}")
PY
"$root/bootstrap" --exe "$tmp/sexp-atom-strings" \
  "$root/examples/sexp-atom-strings.fw" \
  >"$tmp/sexp-atom-strings-build.out"
"$tmp/sexp-atom-strings"
"$root/bootstrap" --exe "$tmp/sexp-span-to-byte-list" \
  "$root/examples/sexp-span-to-byte-list.fw" \
  >"$tmp/sexp-span-to-byte-list-build.out"
"$tmp/sexp-span-to-byte-list"
"$root/bootstrap" --exe "$tmp/sexp-lexical-token-count" \
  "$root/examples/sexp-lexical-token-count.fw" \
  >"$tmp/sexp-lexical-token-count-build.out"
"$tmp/sexp-lexical-token-count"
"$root/bootstrap" --exe "$tmp/sexp-token-span" \
  "$root/examples/sexp-token-span.fw" \
  >"$tmp/sexp-token-span-build.out"
"$tmp/sexp-token-span"
"$root/bootstrap" --exe "$tmp/sexp-token-span-order" \
  "$root/examples/sexp-token-span-order.fw" \
  >"$tmp/sexp-token-span-order-build.out"
"$tmp/sexp-token-span-order"
"$root/bootstrap" --exe "$tmp/sexp-nesting-balanced" \
  "$root/examples/sexp-nesting-balanced.fw" \
  >"$tmp/sexp-nesting-balanced-build.out"
"$tmp/sexp-nesting-balanced"
"$root/bootstrap" --check "$root/src/lib/sexp-builder-lib.fw" \
  >"$tmp/sexp-builder-lib-check.out"
"$root/bootstrap" --exe "$tmp/sexp-ast-builder" \
  "$root/examples/sexp-ast-builder.fw" \
  >"$tmp/sexp-ast-builder-build.out"
"$tmp/sexp-ast-builder"
"$root/bootstrap" --check "$root/examples/module-definition-sharing-repro.fw" \
  >"$tmp/module-definition-sharing-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/module-definition-sharing" \
  "$root/examples/module-definition-sharing-repro.fw" \
  >"$tmp/module-definition-sharing-build.out"
"$tmp/module-definition-sharing"
"$root/bootstrap" --check "$root/examples/sexp-span-ast-reader.fw" \
  >"$tmp/sexp-span-ast-reader-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/sexp-span-ast-reader" \
  "$root/examples/sexp-span-ast-reader.fw" \
  >"$tmp/sexp-span-ast-reader-build.out"
"$tmp/sexp-span-ast-reader"
"$root/bootstrap" --check "$root/examples/sexp-source-position.fw" \
  >"$tmp/sexp-source-position-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/sexp-source-position" \
  "$root/examples/sexp-source-position.fw" \
  >"$tmp/sexp-source-position-build.out"
"$tmp/sexp-source-position"

# The native reader loads source through the file library, parses it, and
# reports success, syntax errors, file errors, and missing arguments.
"$root/bootstrap" --check "$root/examples/sexp-reader-file-demo.fw" \
  >"$tmp/sexp-reader-file-demo-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/sexp-reader-file-demo" \
  "$root/examples/sexp-reader-file-demo.fw" \
  >"$tmp/sexp-reader-file-demo-build.out"
reader_file_tmp="$tmp/sexp-reader-file-demo-fixtures"
mkdir -p "$reader_file_tmp"
printf '(module (main))\n' >"$reader_file_tmp/valid.scm"
printf '(module\n' >"$reader_file_tmp/malformed.scm"
(cd "$reader_file_tmp" && "$tmp/sexp-reader-file-demo" valid.scm) \
  >"$tmp/sexp-reader-file-valid.out"
grep -Fxq 'parsed first form: list' "$tmp/sexp-reader-file-valid.out"
(cd "$reader_file_tmp" && "$tmp/sexp-reader-file-demo" malformed.scm) \
  >"$tmp/sexp-reader-file-malformed.out"
grep -Fxq 'parse error: unclosed list' "$tmp/sexp-reader-file-malformed.out"
(cd "$reader_file_tmp" && "$tmp/sexp-reader-file-demo" missing.scm) \
  >"$tmp/sexp-reader-file-missing.out"
grep -Fq 'read error: readFile: ' "$tmp/sexp-reader-file-missing.out"
"$tmp/sexp-reader-file-demo" >"$tmp/sexp-reader-file-usage.out"
grep -Fxq 'usage: sexp-reader-file-demo SOURCE' "$tmp/sexp-reader-file-usage.out"

# Path joining and parent-directory extraction are ordinary library code;
# filesystem canonicalization remains a generic deferred runtime operation.
"$root/bootstrap" --check "$root/src/lib/path-lib.fw" \
  >"$tmp/path-lib-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/path-resolution" \
  "$root/examples/path-resolution.fw" >"$tmp/path-resolution-build.out"
"$tmp/path-resolution" >"$tmp/path-resolution.out"
printf '/project/src/../lib/units.fw\n/vendor/units.fw\n/project/é/\n/\n' \
  >"$tmp/path-resolution-expected.out"
printf '%s\n' "$root/src/lib/list-lib.fw" \
  >>"$tmp/path-resolution-expected.out"
cmp "$tmp/path-resolution-expected.out" "$tmp/path-resolution.out"

# The object-language loader library combines native file IO with its
# self-hosted S-expression parser and returns import paths as typed data.
"$root/bootstrap" --check "$root/src/lib/module-loader-lib.fw" \
  >"$tmp/module-loader-lib-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/module-import-file-manifest" \
  "$root/examples/module-import-file-manifest.fw" \
  >"$tmp/module-import-file-manifest-build.out"
(cd "$root" && "$tmp/module-import-file-manifest") \
  >"$tmp/module-import-file-manifest.out"
printf '%s\n' "$root/examples/modules/child.fw" \
  >"$tmp/module-import-file-manifest-expected.out"
cmp "$tmp/module-import-file-manifest-expected.out" \
  "$tmp/module-import-file-manifest.out"

# The object-language graph loader follows a relative child, returns postorder
# canonical paths, and bounds missing-file and cycle failures at the default
# native evaluator budget.
echo 'module graph loader: build'
"$root/bootstrap" --check "$root/examples/module-graph-loader.fw" \
  >"$tmp/module-graph-loader-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/module-graph-loader" \
  "$root/examples/module-graph-loader.fw" \
  >"$tmp/module-graph-loader-build.out"
module_graph_tmp=$(mktemp -d /tmp/gXXXX)
printf '(module(import "c"))\n' >"$module_graph_tmp/r"
printf '(module)\n' >"$module_graph_tmp/c"
module_graph_root=$(CDPATH= cd -- "$module_graph_tmp" && pwd -P)
echo 'module graph loader: relative child'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader.out"
printf '%s\n' "$module_graph_root/c" "$module_graph_root/r" \
  >"$tmp/module-graph-loader-expected.out"
cmp "$tmp/module-graph-loader-expected.out" \
  "$tmp/module-graph-loader.out"
printf '(module(import "c")(import "./c"))\n' >"$module_graph_tmp/r"
printf '(module)\n' >"$module_graph_tmp/c"
echo 'module graph loader: repeated canonical import'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader-repeated.out"
printf '%s\n' "$module_graph_root/c" "$module_graph_root/r" \
  >"$tmp/module-graph-loader-repeated-expected.out"
cmp "$tmp/module-graph-loader-repeated-expected.out" \
  "$tmp/module-graph-loader-repeated.out"
printf '(module(import "c")(import "./c")(import "%s/src/lib/console-lib.fw")(main (app writeLine "ok")))\n' \
  "$root" >"$module_graph_tmp/r"
printf '(module(type Shared * (forall (A *) A)))\n' \
  >"$module_graph_tmp/c"
echo 'bootstrap reference: repeated canonical import deduplicates declarations'
"$root/bootstrap" --check "$module_graph_tmp/r" \
  >"$tmp/module-graph-loader-repeated-bootstrap.out"
printf '(module(import "a")(import "b"))\n' >"$module_graph_tmp/r"
printf '(module(import "c"))\n' >"$module_graph_tmp/a"
printf '(module(import "c"))\n' >"$module_graph_tmp/b"
printf '(module)\n' >"$module_graph_tmp/c"
echo 'module graph loader: diamond imports preserve first postorder'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader-diamond.out"
printf '%s\n' "$module_graph_root/c" "$module_graph_root/a" \
  "$module_graph_root/b" "$module_graph_root/r" \
  >"$tmp/module-graph-loader-diamond-expected.out"
cmp "$tmp/module-graph-loader-diamond-expected.out" \
  "$tmp/module-graph-loader-diamond.out"
printf '(module(import "builtin:typed-exp")(import "builtin:runtime/v1"))\n' \
  >"$module_graph_tmp/r"
printf '(module(import "builtin:runtime/v1"))\n' \
  >"$module_graph_tmp/single-builtin"
echo 'module graph loader: single supported builtin'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" single-builtin) \
  >"$tmp/module-graph-loader-single-builtin.out"
printf '%s\n' 'builtin:runtime/v1' "$module_graph_root/single-builtin" \
  >"$tmp/module-graph-loader-single-builtin-expected.out"
cmp "$tmp/module-graph-loader-single-builtin-expected.out" \
  "$tmp/module-graph-loader-single-builtin.out"
echo 'module graph loader: supported builtins'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader-builtins.out"
printf '%s\n' 'builtin:typed-exp' 'builtin:runtime/v1' \
  "$module_graph_root/r" >"$tmp/module-graph-loader-builtins-expected.out"
cmp "$tmp/module-graph-loader-builtins-expected.out" \
  "$tmp/module-graph-loader-builtins.out"
printf '(module(import "builtin:unknown/v1"))\n' >"$module_graph_tmp/r"
echo 'module graph loader: unsupported builtin'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader-builtin-error.out"
grep -Fxq 'unsupported builtin module: builtin:unknown/v1' \
  "$tmp/module-graph-loader-builtin-error.out"
printf '(module(import "missing"))\n' >"$module_graph_tmp/r"
echo 'module graph loader: missing child'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader-missing.out"
grep -Fq 'canonicalizePath:' "$tmp/module-graph-loader-missing.out"
printf '(module(import "r"))\n' >"$module_graph_tmp/r"
echo 'module graph loader: cycle'
(cd "$module_graph_tmp" && "$tmp/module-graph-loader" r) \
  >"$tmp/module-graph-loader-cycle.out"
grep -Fxq 'cyclic module import' "$tmp/module-graph-loader-cycle.out"
rm -rf "$module_graph_tmp"
module_graph_tmp=

# The object-language module library parses a source module and extracts its
# import manifest without host-side AST inspection.
"$root/bootstrap" --check "$root/src/lib/sexp-module-lib.fw" \
  >"$tmp/sexp-module-lib-check.out"
"$root/bootstrap" --fuel 100000000 --exe "$tmp/sexp-module-import-manifest" \
  "$root/examples/sexp-module-import-manifest.fw" \
  >"$tmp/sexp-module-import-manifest-build.out"
"$tmp/sexp-module-import-manifest" \
  >"$tmp/sexp-module-import-manifest.out"
printf 'alpha.fw\n' >"$tmp/sexp-module-import-manifest-expected.out"
cmp "$tmp/sexp-module-import-manifest-expected.out" \
  "$tmp/sexp-module-import-manifest.out"

# Native Boolean entrypoints are emitted as C and linked to machine code.
"$root/bootstrap" --exe "$tmp/native-true" "$root/examples/if-true.fw" \
  >"$tmp/native-true-build.out"
"$tmp/native-true"
"$root/bootstrap" --emit-c "$tmp/native-false.c" "$root/examples/if-false.fw" \
  >"$tmp/native-false-build.out"
cc -std=c11 -Wall -Wextra -Werror -Wno-unused-function \
  "$tmp/native-false.c" -o "$tmp/native-false"
set +e
"$tmp/native-false"
native_false_status=$?
set -e
if [ "$native_false_status" -ne 1 ]; then
  echo "native Church false exited $native_false_status instead of 1" >&2
  exit 1
fi

# Derived fixpoint expansion delays recursive function calls under the
# function lambda, so a terminating recursive call works with native CBV.
"$root/bootstrap" --exe "$tmp/fix-function-recursion" \
  "$root/examples/fix-function-recursion.fw" \
  >"$tmp/fix-function-recursion-build.out"
"$tmp/fix-function-recursion"
"$root/bootstrap" --exe "$tmp/list-length-one" \
  "$root/examples/modules/list-length-one.fw" \
  >"$tmp/list-length-one-build.out"
"$tmp/list-length-one"
"$root/bootstrap" --exe "$tmp/list-length-two" \
  "$root/examples/modules/list-length.fw" \
  >"$tmp/list-length-two-build.out"
set +e
"$tmp/list-length-two"
native_list_length_two_status=$?
set -e
if [ "$native_list_length_two_status" -ne 1 ]; then
  echo "native two-element list check exited $native_list_length_two_status instead of 1" >&2
  exit 1
fi
"$root/bootstrap" --fuel 100 --exe "$tmp/fix-function-diverges" \
  "$root/examples/fix-function-diverges.fw" \
  >"$tmp/fix-function-diverges-build.out"
if "$tmp/fix-function-diverges" >"$tmp/fix-function-diverges.out" \
    2>"$tmp/fix-function-diverges.err"; then
  echo 'divergent recursive function unexpectedly terminated' >&2
  exit 1
fi
grep -Fq 'runtime error: evaluation fuel exhausted' \
  "$tmp/fix-function-diverges.err"

"$root/bootstrap" --exe "$tmp/native-io-bind" \
  "$root/examples/native-io-bind-demo.fw" >"$tmp/native-io-bind-build.out"
"$tmp/native-io-bind"
if "$root/bootstrap" --exe "$tmp/not-a-bool" "$root/examples/identity.fw" \
    >"$tmp/native-rejected.out" 2>"$tmp/native-rejected.err"; then
  echo 'native executable accepted a non-Boolean entrypoint' >&2
  exit 1
fi
grep -Fq 'entrypoint must return Church Bool' "$tmp/native-rejected.err"

# Runtime globals are typechecked, but effects occur only when a native IO
# entrypoint is invoked. The library's bind function preserves action order.
"$root/bootstrap" --check "$root/examples/native-io-write-bool.fw" \
  >"$tmp/native-io-check.out"
"$root/bootstrap" --exe "$tmp/native-io-write-bool" \
  "$root/examples/native-io-write-bool.fw" >"$tmp/native-io-build.out"
if grep -Fxq 'true' "$tmp/native-io-build.out" ||
    grep -Fxq 'false' "$tmp/native-io-build.out"; then
  echo 'IO action ran during compilation instead of executable startup' >&2
  exit 1
fi
"$tmp/native-io-write-bool" >"$tmp/native-io-write.out"
printf 'true\nfalse\n' >"$tmp/native-io-expected.out"
cmp "$tmp/native-io-expected.out" "$tmp/native-io-write.out"
"$root/bootstrap" --exe "$tmp/native-io-repeat" \
  "$root/examples/native-io-repeat.fw" >"$tmp/native-io-repeat-build.out"
"$tmp/native-io-repeat" >"$tmp/native-io-repeat.out"
printf 'true\ntrue\n' >"$tmp/native-io-repeat-expected.out"
cmp "$tmp/native-io-repeat-expected.out" "$tmp/native-io-repeat.out"
if "$root/bootstrap" --run "$root/examples/native-io-write-bool.fw" \
    >"$tmp/native-io-run.out" 2>"$tmp/native-io-run.err"; then
  echo 'interpreter unexpectedly executed a native runtime primitive' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' "$tmp/native-io-run.err"
if "$root/bootstrap" --emit-core "$root/examples/native-io-write-bool.fw" \
    >"$tmp/native-io-core.out" 2>"$tmp/native-io-core.err"; then
  echo 'runtime primitive unexpectedly emitted as a standalone core term' >&2
  exit 1
fi
grep -Fq 'cannot emit an open core term with runtime primitives' \
  "$tmp/native-io-core.err"
if "$root/bootstrap" --exe "$tmp/bad-native-io" \
    "$root/examples/bad-native-io-type.fw" >"$tmp/native-io-bad.out" \
    2>"$tmp/native-io-bad.err"; then
  echo 'native runtime accepted a mismatched primitive argument type' >&2
  exit 1
fi
test ! -e "$tmp/bad-native-io"
grep -Fq 'function argument type mismatch' "$tmp/native-io-bad.err"
if "$root/bootstrap" --check "$root/examples/bad-native-runtime-symbol.fw" \
    >"$tmp/native-symbol-bad.out" 2>"$tmp/native-symbol-bad.err"; then
  echo 'unknown runtime symbol unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq 'unbound term variable writeMissing' "$tmp/native-symbol-bad.err"

# UTF-8 string literals lower to typed runtime values; writeLine is composed
# from writeString and bind in the library, while output happens only at run.
"$root/bootstrap" --check "$root/examples/native-io-write-line.fw" \
  >"$tmp/native-io-string-check.out"
"$root/bootstrap" --exe "$tmp/native-io-write-line" \
  "$root/examples/native-io-write-line.fw" >"$tmp/native-io-string-build.out"
if grep -Fq 'hello from fomega-mui' "$tmp/native-io-string-build.out"; then
  echo 'writeLine action ran during compilation' >&2
  exit 1
fi
"$tmp/native-io-write-line" >"$tmp/native-io-string.out"
printf 'hello from fomega-mui\n' >"$tmp/native-io-string-expected.out"
cmp "$tmp/native-io-string-expected.out" "$tmp/native-io-string.out"
"$root/bootstrap" --exe "$tmp/native-io-string-bytes" \
  "$root/examples/native-io-string-bytes.fw" >"$tmp/native-io-string-bytes-build.out"
"$tmp/native-io-string-bytes" >"$tmp/native-io-string-bytes.out"
printf 'A\000h\303\251' >"$tmp/native-io-string-bytes-expected.out"
cmp "$tmp/native-io-string-bytes-expected.out" "$tmp/native-io-string-bytes.out"
"$root/bootstrap" --exe "$tmp/native-io-string-escapes" \
  "$root/examples/native-io-string-escapes.fw" \
  >"$tmp/native-io-string-escapes-build.out"
"$tmp/native-io-string-escapes" >"$tmp/native-io-string-escapes.out"
python3 - "$tmp/native-io-string-escapes-expected.out" <<'PY'
import sys
with open(sys.argv[1], "wb") as output:
    output.write(b"\t\\\"\r")
PY
cmp "$tmp/native-io-string-escapes-expected.out" \
  "$tmp/native-io-string-escapes.out"
"$root/bootstrap" --exe "$tmp/native-io-constructed-string" \
  "$root/examples/native-io-constructed-string.fw" \
  >"$tmp/native-io-constructed-string-build.out"
"$tmp/native-io-constructed-string" >"$tmp/native-io-constructed-string.out"
printf '\000' >"$tmp/native-io-constructed-string-expected.out"
cmp "$tmp/native-io-constructed-string-expected.out" \
  "$tmp/native-io-constructed-string.out"
"$root/bootstrap" --exe "$tmp/native-string-empty-fold" \
  "$root/examples/native-string-empty-fold.fw" >"$tmp/native-string-empty-fold-build.out"
"$tmp/native-string-empty-fold"
"$root/bootstrap" --exe "$tmp/native-string-nonempty-fold" \
  "$root/examples/native-string-nonempty-fold.fw" \
  >"$tmp/native-string-nonempty-fold-build.out"
set +e
"$tmp/native-string-nonempty-fold"
native_string_nonempty_status=$?
set -e
if [ "$native_string_nonempty_status" -ne 1 ]; then
  echo "nonempty Church String probe exited $native_string_nonempty_status instead of 1" >&2
  exit 1
fi
"$root/bootstrap" --exe "$tmp/native-string-fold-left" \
  "$root/examples/native-string-fold-left.fw" \
  >"$tmp/native-string-fold-left-build.out"
"$tmp/native-string-fold-left" >"$tmp/native-string-fold-left.out"
printf 'aébc\n\n' >"$tmp/native-string-fold-left-expected.out"
cmp "$tmp/native-string-fold-left-expected.out" \
  "$tmp/native-string-fold-left.out"
if "$root/bootstrap" --run "$root/examples/native-string-fold-left.fw" \
    >"$tmp/native-string-fold-left-run.out" \
    2>"$tmp/native-string-fold-left-run.err"; then
  echo 'interpreted mode unexpectedly executed the native byte fold' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' \
  "$tmp/native-string-fold-left-run.err"
"$root/bootstrap" --exe "$tmp/native-string-fold-left-last-byte" \
  "$root/examples/native-string-fold-left-last-byte.fw" \
  >"$tmp/native-string-fold-left-last-byte-build.out"
"$tmp/native-string-fold-left-last-byte" \
  >"$tmp/native-string-fold-left-last-byte.out"
grep -Fxq true "$tmp/native-string-fold-left-last-byte.out"
"$root/bootstrap" --exe "$tmp/native-byte-equal-constructed" \
  "$root/examples/native-byte-equal-constructed.fw" \
  >"$tmp/native-byte-equal-constructed-build.out"
"$tmp/native-byte-equal-constructed" \
  >"$tmp/native-byte-equal-constructed.out"
grep -Fxq true "$tmp/native-byte-equal-constructed.out"
"$root/bootstrap" --exe "$tmp/native-byte-equal-false" \
  "$root/examples/native-byte-equal-false.fw" \
  >"$tmp/native-byte-equal-false-build.out"
"$tmp/native-byte-equal-false" >"$tmp/native-byte-equal-false.out"
grep -Fxq false "$tmp/native-byte-equal-false.out"
"$root/bootstrap" --exe "$tmp/native-string-contains-byte" \
  "$root/examples/native-string-contains-byte.fw" \
  >"$tmp/native-string-contains-byte-build.out"
"$tmp/native-string-contains-byte" >"$tmp/native-string-contains-byte.out"
grep -Fxq true "$tmp/native-string-contains-byte.out"
"$root/bootstrap" --exe "$tmp/native-string-contains-byte-false" \
  "$root/examples/native-string-contains-byte-false.fw" \
  >"$tmp/native-string-contains-byte-false-build.out"
"$tmp/native-string-contains-byte-false" \
  >"$tmp/native-string-contains-byte-false.out"
grep -Fxq false "$tmp/native-string-contains-byte-false.out"
"$root/bootstrap" --exe "$tmp/native-string-equal" \
  "$root/examples/native-string-equal.fw" \
  >"$tmp/native-string-equal-build.out"
"$tmp/native-string-equal" >"$tmp/native-string-equal.out"
grep -Fxq true "$tmp/native-string-equal.out"
"$root/bootstrap" --exe "$tmp/native-string-equal-false" \
  "$root/examples/native-string-equal-false.fw" \
  >"$tmp/native-string-equal-false-build.out"
"$tmp/native-string-equal-false" >"$tmp/native-string-equal-false.out"
grep -Fxq false "$tmp/native-string-equal-false.out"
"$root/bootstrap" --exe "$tmp/native-string-starts-with" \
  "$root/examples/native-string-starts-with.fw" \
  >"$tmp/native-string-starts-with-build.out"
"$tmp/native-string-starts-with" >"$tmp/native-string-starts-with.out"
grep -Fxq true "$tmp/native-string-starts-with.out"
"$root/bootstrap" --exe "$tmp/native-string-starts-with-false" \
  "$root/examples/native-string-starts-with-false.fw" \
  >"$tmp/native-string-starts-with-false-build.out"
"$tmp/native-string-starts-with-false" \
  >"$tmp/native-string-starts-with-false.out"
grep -Fxq false "$tmp/native-string-starts-with-false.out"
"$root/bootstrap" --fuel 20 --exe "$tmp/native-string-fold-left-fuel" \
  "$root/examples/native-string-fold-left-last-byte.fw" \
  >"$tmp/native-string-fold-left-fuel-build.out"
if "$tmp/native-string-fold-left-fuel" \
    >"$tmp/native-string-fold-left-fuel.out" \
    2>"$tmp/native-string-fold-left-fuel.err"; then
  echo 'large byte fold unexpectedly ignored its runtime fuel limit' >&2
  exit 1
fi
grep -Fq 'runtime error: evaluation fuel exhausted' \
  "$tmp/native-string-fold-left-fuel.err"
if "$root/bootstrap" --check "$root/examples/bad-bytes-runtime-order.fw" \
    >"$tmp/bytes-runtime-order.out" 2>"$tmp/bytes-runtime-order.err"; then
  echo 'byte iteration runtime import unexpectedly skipped its ABI prerequisite' >&2
  exit 1
fi
grep -Fq 'builtin:bytes/v1 requires `builtin:runtime/v1` to be imported first' \
  "$tmp/bytes-runtime-order.err"
if "$root/bootstrap" --check "$root/examples/bad-native-fold-byte-type.fw" \
    >"$tmp/bytes-fold-type.out" 2>"$tmp/bytes-fold-type.err"; then
  echo 'byte fold accepted a callback with the wrong byte type' >&2
  exit 1
fi
grep -Fq 'function argument type mismatch' "$tmp/bytes-fold-type.err"

# Index is a bounded generic Church-natural runtime value. The library API
# exposes the same eliminator shape as an ordinary Church natural, while the
# native backend stores it compactly for source-position updates.
"$root/bootstrap" --check "$root/examples/native-index-basic.fw" \
  >"$tmp/native-index-basic-check.out"
"$root/bootstrap" --exe "$tmp/native-index-basic" \
  "$root/examples/native-index-basic.fw" >"$tmp/native-index-basic-build.out"
"$tmp/native-index-basic" >"$tmp/native-index-basic.out"
printf 'true\ntrue\ntrue\nfalse\ntrue\n' \
  >"$tmp/native-index-basic-expected.out"
cmp "$tmp/native-index-basic-expected.out" "$tmp/native-index-basic.out"
"$root/bootstrap" --exe "$tmp/native-index-boundary" \
  "$root/examples/native-index-boundary.fw" \
  >"$tmp/native-index-boundary-build.out"
"$tmp/native-index-boundary" >"$tmp/native-index-boundary.out"
printf 'true\nfalse\n' >"$tmp/native-index-boundary-expected.out"
cmp "$tmp/native-index-boundary-expected.out" "$tmp/native-index-boundary.out"
python3 - "$tmp/index-limit.txt" <<'PY'
from pathlib import Path
import sys

Path(sys.argv[1]).write_bytes(b"x" * 1_048_576)
PY
cat >"$generated_index_source" <<EOF
(module
  (import "../src/lib/index-lib.fw")
  (import "../src/lib/file-lib.fw")
  (import "../src/lib/bytes-lib.fw")

  (type FileContentsResult * (tapp (tapp Result Error) String))
  (def countBytes (-> String Index)
    (lam (source String)
      (app
        (app
          (app (tapp foldBytesLeft Index) source)
          (lam (count Index)
            (lam (ignoredByte Byte) (app indexSucc count))))
        indexZero)))
  (def handleFile (-> FileContentsResult (tapp IO Unit))
    (lam (result FileContentsResult)
      (app
        (app (tapp result (tapp IO Unit))
          (lam (error Error) (app writeBool false)))
          (lam (source String)
            (app writeBool
              (app (app indexEqual (app indexSucc (app countBytes source)))
                indexLimit))))))
  (def fileCountAction (tapp IO Unit)
    (app
      (app (tapp (tapp bind FileContentsResult) Unit)
        (app readFile "$tmp/index-limit.txt"))
      handleFile))
  (main fileCountAction))
EOF
"$root/bootstrap" --fuel 10000000 --exe "$tmp/native-index-limit" \
  "$generated_index_source" >"$tmp/native-index-limit-build.out"
"$tmp/native-index-limit" >"$tmp/native-index-limit.out"
grep -Fxq true "$tmp/native-index-limit.out"
"$root/bootstrap" --exe "$tmp/native-index-overflow" \
  "$root/examples/native-index-overflow.fw" \
  >"$tmp/native-index-overflow-build.out"
if "$tmp/native-index-overflow" >"$tmp/native-index-overflow.out" \
    2>"$tmp/native-index-overflow.err"; then
  echo 'Index successor unexpectedly exceeded its documented bound' >&2
  exit 1
fi
grep -Fq 'runtime error: Index limit exceeded' \
  "$tmp/native-index-overflow.err"
if "$root/bootstrap" --check "$root/examples/bad-native-index-order.fw" \
    >"$tmp/native-index-order.out" 2>"$tmp/native-index-order.err"; then
  echo 'Index runtime unexpectedly accepted the wrong import order' >&2
  exit 1
fi
grep -Fq 'builtin:index/v1 requires `builtin:runtime/v1` to be imported first' \
  "$tmp/native-index-order.err"
if "$root/bootstrap" --check "$root/examples/bad-native-index-encoding.fw" \
    >"$tmp/native-index-encoding.out" 2>"$tmp/native-index-encoding.err"; then
  echo 'Index runtime unexpectedly accepted a mismatched encoding' >&2
  exit 1
fi
grep -Fq 'builtin:index/v1 requires `Index` to use the Church natural encoding' \
  "$tmp/native-index-encoding.err"
if "$root/bootstrap" --run "$root/examples/native-index-basic.fw" \
    >"$tmp/native-index-run.out" 2>"$tmp/native-index-run.err"; then
  echo 'native Index runtime unexpectedly ran in the interpreter' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' \
  "$tmp/native-index-run.err"
if "$root/bootstrap" --emit-core "$root/examples/native-index-basic.fw" \
    >"$tmp/native-index-core.out" 2>"$tmp/native-index-core.err"; then
  echo 'native Index runtime unexpectedly emitted as a closed core term' >&2
  exit 1
fi
grep -Fq 'cannot emit an open core term with runtime primitives' \
  "$tmp/native-index-core.err"

# Generic text slicing retains byte spans while validating UTF-8 boundaries.
"$root/bootstrap" --exe "$tmp/native-text-slice" \
  "$root/examples/native-text-slice.fw" >"$tmp/native-text-slice-build.out"
"$tmp/native-text-slice" >"$tmp/native-text-slice.out"
printf '\né\naéz\nB\n' >"$tmp/native-text-slice-expected.out"
cmp "$tmp/native-text-slice-expected.out" "$tmp/native-text-slice.out"
for slice_case in range-error split-codepoint out-of-bounds; do
  "$root/bootstrap" --exe "$tmp/native-text-slice-$slice_case" \
    "$root/examples/native-text-slice-$slice_case.fw" \
    >"$tmp/native-text-slice-$slice_case-build.out"
  if "$tmp/native-text-slice-$slice_case" \
      >"$tmp/native-text-slice-$slice_case.out" \
      2>"$tmp/native-text-slice-$slice_case.err"; then
    echo "invalid string slice $slice_case unexpectedly ran" >&2
    exit 1
  fi
done
grep -Fq 'runtime error: String slice start exceeds end' \
  "$tmp/native-text-slice-range-error.err"
grep -Fq 'runtime error: String slice splits a UTF-8 code point' \
  "$tmp/native-text-slice-split-codepoint.err"
grep -Fq 'runtime error: String slice end exceeds byte length' \
  "$tmp/native-text-slice-out-of-bounds.err"
if "$root/bootstrap" --check "$root/examples/bad-native-text-order.fw" \
    >"$tmp/native-text-order.out" 2>"$tmp/native-text-order.err"; then
  echo 'text runtime unexpectedly accepted invalid import order' >&2
  exit 1
fi
grep -Fq 'builtin:text/v1 requires `builtin:runtime/v1` to be imported first' \
  "$tmp/native-text-order.err"
if "$root/bootstrap" --run "$root/examples/native-text-slice.fw" \
    >"$tmp/native-text-run.out" 2>"$tmp/native-text-run.err"; then
  echo 'native text runtime unexpectedly ran in the interpreter' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' "$tmp/native-text-run.err"
if "$root/bootstrap" --emit-core "$root/examples/native-text-slice.fw" \
    >"$tmp/native-text-core.out" 2>"$tmp/native-text-core.err"; then
  echo 'native text runtime unexpectedly emitted as a closed core term' >&2
  exit 1
fi
grep -Fq 'cannot emit an open core term with runtime primitives' \
  "$tmp/native-text-core.err"

# The generic span operation handles the full documented source-size bound.
python3 - "$tmp/text-slice-input.txt" "$tmp/text-slice-expected.txt" <<'PY'
from pathlib import Path
import sys

payload = b"x" * 1_048_576
Path(sys.argv[1]).write_bytes(payload)
Path(sys.argv[2]).write_bytes(payload + b"\n")
PY
cat >"$generated_text_source" <<EOF
(module
  (import "../src/lib/console-lib.fw")
  (import "../src/lib/file-lib.fw")
  (import "../src/lib/bytes-lib.fw")
  (import "../src/lib/index-lib.fw")
  (import "../src/lib/text-lib.fw")
  (type FileContentsResult * (tapp (tapp Result Error) String))
  (def countBytes (-> String Index)
    (lam (source String)
      (app
        (app
          (app (tapp foldBytesLeft Index) source)
          (lam (count Index)
            (lam (ignoredByte Byte) (app indexSucc count))))
        indexZero)))
  (def printFile (-> FileContentsResult (tapp IO Unit))
    (lam (result FileContentsResult)
      (app (app (tapp result (tapp IO Unit))
        (lam (error Error) (app writeBool false)))
        (lam (source String)
          (app writeLine
            (app (app (app sliceString source) indexZero)
              (app countBytes source)))))))
  (main
    (app (app (tapp (tapp bind FileContentsResult) Unit)
      (app readFile "$tmp/text-slice-input.txt")) printFile)))
EOF
"$root/bootstrap" --fuel 10000000 --exe "$tmp/native-text-slice-limit" \
  "$generated_text_source" >"$tmp/native-text-slice-limit-build.out"
"$tmp/native-text-slice-limit" >"$tmp/native-text-slice-limit.out"
cmp "$tmp/text-slice-expected.txt" "$tmp/native-text-slice-limit.out"

# Pure library operations exercise Church bytes, strings, and the
# call-by-value-safe Church sequence without runtime-specific list operations.
"$root/bootstrap" --fuel 10000000 --exe "$tmp/library-string-ops" \
  "$root/examples/library-string-ops.fw" \
  >"$tmp/library-string-ops-build.out"
"$tmp/library-string-ops"
"$root/bootstrap" --exe "$tmp/library-seq-ops" \
  "$root/examples/library-seq-ops.fw" \
  >"$tmp/library-seq-ops-build.out"
"$tmp/library-seq-ops"
"$root/bootstrap" --exe "$tmp/library-seq-append" \
  "$root/examples/library-seq-append.fw" \
  >"$tmp/library-seq-append-build.out"
"$tmp/library-seq-append"
"$root/bootstrap" --exe "$tmp/library-seq-reverse" \
  "$root/examples/library-seq-reverse.fw" \
  >"$tmp/library-seq-reverse-build.out"
"$tmp/library-seq-reverse"

if "$root/bootstrap" --check "$root/examples/bad-native-string-type.fw" \
    >"$tmp/native-io-string-bad.out" 2>"$tmp/native-io-string-bad.err"; then
  echo 'writeString accepted a non-String value' >&2
  exit 1
fi
grep -Fq 'function argument type mismatch' "$tmp/native-io-string-bad.err"
if "$root/bootstrap" --check "$root/examples/bad-native-string-escape.fw" \
    >"$tmp/native-io-string-escape.out" 2>"$tmp/native-io-string-escape.err"; then
  echo 'invalid string escape unexpectedly parsed' >&2
  exit 1
fi
grep -Fq 'unsupported string escape' "$tmp/native-io-string-escape.err"
if "$root/bootstrap" --check \
    "$root/examples/bad-native-string-without-runtime.fw" \
    >"$tmp/native-io-string-no-runtime.out" \
    2>"$tmp/native-io-string-no-runtime.err"; then
  echo 'a user-defined String alias enabled runtime string literals' >&2
  exit 1
fi
grep -Fq 'string literals require import of builtin:runtime/v1' \
  "$tmp/native-io-string-no-runtime.err"
if [ -e /dev/full ]; then
  set +e
  "$tmp/native-io-write-line" >/dev/full 2>"$tmp/native-io-full.err"
  native_io_full_status=$?
  set -e
  if [ "$native_io_full_status" -ne 70 ]; then
    echo "stdout write failure exited $native_io_full_status instead of 70" >&2
    exit 1
  fi
  grep -Fq 'stdout write failed' "$tmp/native-io-full.err"
fi
{
  printf '(module\n (import "%s")\n (main (app writeString "' \
    "$root/src/lib/console-lib.fw"
  printf '\377'
  printf '")))\n'
} >"$tmp/bad-native-string-utf8.fw"
if "$root/bootstrap" --check "$tmp/bad-native-string-utf8.fw" \
    >"$tmp/native-io-string-utf8.out" 2>"$tmp/native-io-string-utf8.err"; then
  echo 'invalid UTF-8 string unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq 'string literal is not valid UTF-8' "$tmp/native-io-string-utf8.err"
python3 - "$root/src/lib/console-lib.fw" "$tmp" <<'PY'
import sys
library_path, temporary_directory = sys.argv[1:]
path = temporary_directory + "/oversized-native-string.fw"
with open(path, "w", encoding="utf-8") as source:
    source.write('(module\n (import "' + library_path + '")\n'
                 ' (main (app writeString "' + "x" * (1024 * 1024 + 1) + '")))\n')
PY
if "$root/bootstrap" --check "$tmp/oversized-native-string.fw" \
    >"$tmp/native-io-string-large.out" 2>"$tmp/native-io-string-large.err"; then
  echo 'string literal over 1 MiB unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq 'string literal exceeds 1048576 byte limit' \
  "$tmp/native-io-string-large.err"

# Text file actions run only when the CPS IO value is executed. The same read
# action can be replayed, and native filesystem failures become Church Errs.
file_tmp="$tmp/native-files"
mkdir "$file_tmp"
"$root/bootstrap" --exe "$tmp/native-file-read-replay" \
  "$root/examples/native-file-read-replay.fw" >"$tmp/native-file-read-build.out"
"$root/bootstrap" --exe "$tmp/native-file-copy" \
  "$root/examples/native-file-copy.fw" >"$tmp/native-file-copy-build.out"
"$root/bootstrap" --check "$root/examples/native-canonicalize-path.fw" \
  >"$tmp/native-canonicalize-path-check.out"
"$root/bootstrap" --exe "$tmp/native-canonicalize-path" \
  "$root/examples/native-canonicalize-path.fw" \
  >"$tmp/native-canonicalize-path-build.out"
test ! -e "$file_tmp/input.txt"
test ! -e "$file_tmp/copy.txt"
printf 'file \303\251\000contents\n' >"$file_tmp/input.txt"
(cd "$file_tmp" && "$tmp/native-canonicalize-path" input.txt) \
  >"$tmp/native-canonicalize-relative.out"
printf '%s\n' "$file_tmp/input.txt" >"$tmp/native-canonicalize-expected.out"
cmp "$tmp/native-canonicalize-expected.out" \
  "$tmp/native-canonicalize-relative.out"
mkdir "$file_tmp/subdir"
(cd "$file_tmp" && "$tmp/native-canonicalize-path" subdir/../input.txt) \
  >"$tmp/native-canonicalize-dotdot.out"
cmp "$tmp/native-canonicalize-expected.out" \
  "$tmp/native-canonicalize-dotdot.out"
ln -s input.txt "$file_tmp/input-link.txt"
(cd "$file_tmp" && "$tmp/native-canonicalize-path" input-link.txt) \
  >"$tmp/native-canonicalize-symlink.out"
cmp "$tmp/native-canonicalize-expected.out" \
  "$tmp/native-canonicalize-symlink.out"
(cd "$file_tmp" && "$tmp/native-canonicalize-path" missing.txt) \
  >"$tmp/native-canonicalize-missing.out"
grep -Fq 'path error: canonicalizePath: ' \
  "$tmp/native-canonicalize-missing.out"
if "$root/bootstrap" --run "$root/examples/native-canonicalize-path.fw" \
    >"$tmp/native-canonicalize-run.out" 2>"$tmp/native-canonicalize-run.err"; then
  echo 'interpreter unexpectedly executed canonicalizePath' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' \
  "$tmp/native-canonicalize-run.err"
if "$root/bootstrap" --check \
    "$root/examples/bad-native-canonicalize-path-type.fw" \
    >"$tmp/native-canonicalize-type.out" \
    2>"$tmp/native-canonicalize-type.err"; then
  echo 'canonicalizePath accepted a non-String path' >&2
  exit 1
fi
grep -Fq 'function argument type mismatch' \
  "$tmp/native-canonicalize-type.err"
(cd "$file_tmp" && "$tmp/native-file-read-replay" >read-replay.out)
cat "$file_tmp/input.txt" "$file_tmp/input.txt" >"$tmp/native-file-read-expected.out"
cmp "$tmp/native-file-read-expected.out" "$file_tmp/read-replay.out"
printf 'previous longer file content\n' >"$file_tmp/copy.txt"
(cd "$file_tmp" && "$tmp/native-file-copy" >copy.out)
cmp "$file_tmp/input.txt" "$file_tmp/copy.txt"
printf 'copied\n' >"$tmp/native-file-copy-expected.out"
cmp "$tmp/native-file-copy-expected.out" "$file_tmp/copy.out"
rm "$file_tmp/copy.txt"
mkdir "$file_tmp/copy.txt"
(cd "$file_tmp" && "$tmp/native-file-copy" >write-error.out)
grep -Fq 'write error: writeFile:' "$file_tmp/write-error.out"
rmdir "$file_tmp/copy.txt"
rm "$file_tmp/input.txt"
(cd "$file_tmp" && "$tmp/native-file-copy" >missing-error.out)
grep -Fq 'read error: readFile:' "$file_tmp/missing-error.out"
python3 - "$file_tmp/input.txt" <<'PY'
import sys
with open(sys.argv[1], "wb") as output:
    output.write(b"x" * (1024 * 1024 + 1))
PY
(cd "$file_tmp" && "$tmp/native-file-copy" >large-error.out)
grep -Fq 'readFile: file exceeds 1 MiB limit' "$file_tmp/large-error.out"
printf '\377\n' >"$file_tmp/input.txt"
(cd "$file_tmp" && "$tmp/native-file-copy" >utf8-error.out)
grep -Fq 'readFile: file is not valid UTF-8' "$file_tmp/utf8-error.out"
if "$root/bootstrap" --run "$root/examples/native-file-copy.fw" \
    >"$tmp/native-file-run.out" 2>"$tmp/native-file-run.err"; then
  echo 'interpreter unexpectedly executed a native filesystem primitive' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' \
  "$tmp/native-file-run.err"
if "$root/bootstrap" --check "$root/examples/bad-native-file-type.fw" \
    >"$tmp/native-file-type.out" 2>"$tmp/native-file-type.err"; then
  echo 'writeFile accepted a non-String argument' >&2
  exit 1
fi
grep -Fq 'function argument type mismatch' "$tmp/native-file-type.err"
if "$root/bootstrap" --check \
    "$root/examples/bad-native-filesystem-result.fw" \
    >"$tmp/native-file-result-shape.out" \
    2>"$tmp/native-file-result-shape.err"; then
  echo 'filesystem ABI accepted a non-Church Result encoding' >&2
  exit 1
fi
grep -Fq 'requires `Result` to use the Church sum encoding' \
  "$tmp/native-file-result-shape.err"

# Command-line arguments are copied into a bounded immutable UTF-8 snapshot
# only when the IO action runs. The native Args value uses its checked Church
# String-list eliminator, so ordinary library code can fold over it.
"$root/bootstrap" --exe "$tmp/native-args-print" \
  "$root/examples/native-args-print.fw" >"$tmp/native-args-build.out"
python3 - "$tmp/native-args-print" <<'PY'
import subprocess
import sys

executable = sys.argv[1].encode()
arguments = [b"", b"two words", "caf\u00e9".encode(), b"* $HOME"]
run = subprocess.run([executable, *arguments], stdout=subprocess.PIPE,
                     stderr=subprocess.PIPE)
expected = b"\ntwo words\n" + "caf\u00e9\n".encode() + b"* $HOME\n"
assert run.returncode == 0, run.stderr
assert run.stdout == expected * 2, (run.stdout, expected * 2)

invalid_inputs = [
    ([b"x" * 65537], b"an argument exceeds 65536 bytes"),
    ([b"x"] * 4097, b"argument count exceeds 4096"),
    ([b"x" * 65536] * 16 + [b"y"], b"arguments exceed 1 MiB total"),
    ([b"\xff"], b"an argument is not valid UTF-8"),
]
for arguments, message in invalid_inputs:
    run = subprocess.run([executable, *arguments], stdout=subprocess.PIPE,
                         stderr=subprocess.PIPE)
    assert run.returncode == 0, run.stderr
    assert message in run.stdout, (message, run.stdout[-200:])
PY
if "$root/bootstrap" --run "$root/examples/native-args-print.fw" \
    >"$tmp/native-args-run.out" 2>"$tmp/native-args-run.err"; then
  echo 'interpreter unexpectedly executed the native argument primitive' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' \
  "$tmp/native-args-run.err"
if "$root/bootstrap" --check \
    "$root/examples/bad-native-args-encoding.fw" \
    >"$tmp/native-args-shape.out" 2>"$tmp/native-args-shape.err"; then
  echo 'argument ABI accepted a non-Church Args encoding' >&2
  exit 1
fi
grep -Fq 'requires `Args` to use the Church String-list encoding' \
  "$tmp/native-args-shape.err"

args_file_tmp="$tmp/native-args-files"
mkdir "$args_file_tmp"
"$root/bootstrap" --exe "$tmp/native-args-file-copy" \
  "$root/examples/native-args-file-copy.fw" \
  >"$tmp/native-args-file-copy-build.out"
printf 'argument-selected file contents\n' >"$args_file_tmp/input.txt"
(cd "$args_file_tmp" && "$tmp/native-args-file-copy" \
  input.txt output.txt >copy.out)
cmp "$args_file_tmp/input.txt" "$args_file_tmp/output.txt"
grep -Fxq 'copied' "$args_file_tmp/copy.out"
(cd "$args_file_tmp" && "$tmp/native-args-file-copy" >no-args.out)
grep -Fxq 'usage: native-args-file-copy INPUT OUTPUT' \
  "$args_file_tmp/no-args.out"
(cd "$args_file_tmp" && "$tmp/native-args-file-copy" \
  input.txt >one-arg.out)
grep -Fxq 'usage: provide both input and output paths' \
  "$args_file_tmp/one-arg.out"
(cd "$args_file_tmp" && "$tmp/native-args-file-copy" \
  input.txt output.txt extra >extra-args.out)
grep -Fxq 'usage: expected exactly two paths' \
  "$args_file_tmp/extra-args.out"
(cd "$args_file_tmp" && "$tmp/native-args-file-copy" \
  missing.txt missing-out.txt >missing-input.out)
grep -Fq 'read error: readFile:' "$args_file_tmp/missing-input.out"
mkdir "$args_file_tmp/blocked-output"
(cd "$args_file_tmp" && "$tmp/native-args-file-copy" \
  input.txt blocked-output >write-error.out)
grep -Fq 'write error: writeFile:' "$args_file_tmp/write-error.out"

# Process actions keep argv boundaries, never pass through a shell, and start
# only when run. Replaying the same action launches a fresh child each time.
"$root/bootstrap" --exe "$tmp/native-process-run" \
  "$root/examples/native-process-run.fw" >"$tmp/native-process-build.out"
if grep -Fxq 'two words' "$tmp/native-process-build.out" ||
    grep -Fxq '* $HOME; echo not-run' "$tmp/native-process-build.out" ||
    grep -Fxq 'process succeeded' "$tmp/native-process-build.out"; then
  echo 'process action ran during native compilation' >&2
  exit 1
fi
"$tmp/native-process-run" >"$tmp/native-process.out"
printf 'two words\n* $HOME; echo not-run\nprocess succeeded\ntwo words\n* $HOME; echo not-run\nprocess succeeded\n' \
  >"$tmp/native-process-expected.out"
cmp "$tmp/native-process-expected.out" "$tmp/native-process.out"
"$root/bootstrap" --exe "$tmp/native-process-failure" \
  "$root/examples/native-process-failure.fw" >"$tmp/native-process-failure-build.out"
"$tmp/native-process-failure" >"$tmp/native-process-failure.out"
grep -Fxq 'process error: runProcess: process exited with status 1' \
  "$tmp/native-process-failure.out"
"$root/bootstrap" --exe "$tmp/native-process-missing" \
  "$root/examples/native-process-missing.fw" >"$tmp/native-process-missing-build.out"
"$tmp/native-process-missing" >"$tmp/native-process-missing.out"
grep -Fxq 'process error: runProcess: could not execute program (errno 2)' \
  "$tmp/native-process-missing.out"
if "$root/bootstrap" --run "$root/examples/native-process-run.fw" \
    >"$tmp/native-process-run.out" 2>"$tmp/native-process-run.err"; then
  echo 'interpreter unexpectedly executed the native process primitive' >&2
  exit 1
fi
grep -Fq 'runtime primitives require native execution' \
  "$tmp/native-process-run.err"

# A public object-language wrapper can invoke the configured C compiler and
# produce a runnable native executable from two command-line paths.
"$root/bootstrap" --exe "$tmp/native-cc-driver" \
  "$root/examples/native-cc-driver.fw" >"$tmp/native-cc-driver-build.out"
cat >"$tmp/native-cc-input.c" <<'EOF'
#include <stdio.h>
int main(void) { puts("built by fomega driver"); return 0; }
EOF
"$tmp/native-cc-driver" "$tmp/native-cc-input.c" "$tmp/native-cc-output" \
  >"$tmp/native-cc-driver.out"
grep -Fxq 'compiled' "$tmp/native-cc-driver.out"
"$tmp/native-cc-output" >"$tmp/native-cc-output.out"
grep -Fxq 'built by fomega driver' "$tmp/native-cc-output.out"

# Parsed spans must survive lexical resolution, syntax expansion, and type
# checking, selecting the failing node and retaining its expansion frames.
cat >"$tmp/located-error.fw" <<'EOF'
(app (lam (x *) x) (lam (y *) y))
EOF
if "$root/bootstrap" --check "$tmp/located-error.fw" >"$tmp/located.out" 2>"$tmp/located.err"; then
  echo 'ill-typed located expression unexpectedly compiled' >&2
  exit 1
fi
grep -Fq "$tmp/located-error.fw:1:6:" "$tmp/located.err"
cat >"$tmp/located-nested-error.fw" <<'EOF'
(app
 (lam (x (forall (A *) A)) x)
 missing)
EOF
if "$root/bootstrap" --check "$tmp/located-nested-error.fw" >"$tmp/located-nested.out" 2>"$tmp/located-nested.err"; then
  echo 'ill-typed nested source expression unexpectedly compiled' >&2
  exit 1
fi
grep -Fq "$tmp/located-nested-error.fw:3:2: unbound term variable missing" \
  "$tmp/located-nested.err"
cat >"$tmp/located-module-error.fw" <<'EOF'
(module
 (import "builtin:typed-exp")
 (main (app (lam (x *) x) (lam (y *) y))))
EOF
if "$root/bootstrap" --check "$tmp/located-module-error.fw" >"$tmp/located-module.out" 2>"$tmp/located-module.err"; then
  echo 'ill-typed module main unexpectedly compiled' >&2
  exit 1
fi
grep -Fq "$tmp/located-module-error.fw:3:13:" "$tmp/located-module.err"

"$root/bootstrap" "$root/examples/identity.fw" >"$tmp/identity.out"
grep -Fq ': ((forall X:*. X) -> (forall X:*. X))' "$tmp/identity.out"
grep -Fq '=> (lambda (x : (forall X:*. X)) x)' "$tmp/identity.out"

"$root/bootstrap" "$root/examples/typecase.fw" >"$tmp/typecase.out"
grep -Fq ': ((forall X:*. X) -> (forall X:*. X))' "$tmp/typecase.out"

"$root/bootstrap" --check "$root/examples/fixpoint.fw" >"$tmp/fixpoint.out"
grep -Fq ': (forall X:*. X)' "$tmp/fixpoint.out"
if grep -Fq '=>' "$tmp/fixpoint.out"; then
  echo 'fixpoint --check unexpectedly evaluated the program' >&2
  exit 1
fi

"$root/bootstrap" --trace-expansion --check "$root/examples/if-under-lambda.fw" >"$tmp/if-under-lambda.out"
grep -Fq ': ((forall C:*. (C -> (C -> C))) -> (forall C:*. (C -> (C -> C))))' "$tmp/if-under-lambda.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/if-under-lambda.out"

# The versioned typed representation API is checked on import and can construct
# a typed Exp identity value from an ordinary module.
"$root/bootstrap" --check "$root/examples/modules/typed-exp-v1-api.fw" \
  >"$tmp/typed-exp-v1-api.out"
grep -Fq 'forall V:' "$tmp/typed-exp-v1-api.out"

"$root/bootstrap" --trace-expansion --check "$root/examples/when-under-lambda.fw" >"$tmp/when-under-lambda.out"
grep -Fq ': ((forall C:*. (C -> (C -> C))) -> (forall C:*. (C -> (C -> C))))' "$tmp/when-under-lambda.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/when-under-lambda.out"

"$root/bootstrap" --trace-expansion "$root/examples/modules/contextual-alias-main.fw" >"$tmp/contextual-alias-main.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/contextual-alias-main.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/contextual-alias-main.out"

# Standard let/if/when supplied by a module must traverse the same v1 object
# syntax registry with the compiler-owned adapters disabled.
"$root/bootstrap" --no-legacy-forms --trace-expansion \
  "$root/examples/modules/standard-object-syntax.fw" >"$tmp/standard-object-syntax.out"
grep -Fq 'Fωμi let expander: verified typed Exp result against host lowering' \
  "$tmp/standard-object-syntax.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' \
  "$tmp/standard-object-syntax.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/standard-object-syntax.out"
for legacy_form in let-nested-if if-under-lambda when-false; do
  if "$root/bootstrap" --no-legacy-forms --check \
      "$root/examples/$legacy_form.fw" >"$tmp/$legacy_form.out" \
      2>"$tmp/$legacy_form.err"; then
    echo "legacy $legacy_form form unexpectedly compiled with adapters disabled" >&2
    exit 1
  fi
done

# Standard and user-authored typed handlers share caller-context type errors.
if "$root/bootstrap" --no-legacy-forms --check \
    "$root/examples/modules/standard-object-syntax-bad-operand.fw" \
    >"$tmp/standard-object-syntax-bad.out" 2>"$tmp/standard-object-syntax-bad.err"; then
  echo 'ill-typed standard object syntax operand unexpectedly compiled' >&2
  exit 1
fi
if "$root/bootstrap" --check \
    "$root/examples/modules/user-object-syntax-bad-operand.fw" \
    >"$tmp/user-object-syntax-bad.out" 2>"$tmp/user-object-syntax-bad.err"; then
  echo 'ill-typed user object syntax operand unexpectedly compiled' >&2
  exit 1
fi
sed -E 's/^error: .*: (inferred type.*)$/\1/' \
  "$tmp/standard-object-syntax-bad.err" >"$tmp/standard-object-syntax-diagnostic.txt"
sed -E 's/^error: .*: (inferred type.*)$/\1/' \
  "$tmp/user-object-syntax-bad.err" >"$tmp/user-object-syntax-diagnostic.txt"
cmp "$tmp/standard-object-syntax-diagnostic.txt" \
  "$tmp/user-object-syntax-diagnostic.txt"

"$root/bootstrap" --trace-expansion "$root/examples/modules/contextual-alias-def.fw" >"$tmp/contextual-alias-def.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/contextual-alias-def.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/contextual-alias-def.out"

"$root/bootstrap" --trace-expansion --check "$root/examples/nested-open-if.fw" >"$tmp/nested-open-if.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/nested-open-if.out"
"$root/bootstrap" --expansion-fuel 5000 --trace-expansion --check \
  "$root/examples/nested-open-if.fw" >"$tmp/shared-expansion-fuel-ok.out"
grep -Fq 'verified typed Exp result against host lowering' \
  "$tmp/shared-expansion-fuel-ok.out"
if "$root/bootstrap" --expansion-fuel 3000 --trace-expansion --check \
    "$root/examples/nested-open-if.fw" >"$tmp/shared-expansion-fuel.out" \
    2>"$tmp/shared-expansion-fuel.err"; then
  echo 'nested object-language expansions unexpectedly reset the compilation budget' >&2
  exit 1
fi
grep -Fq 'object-language expansion fuel exhausted after 3000/3000 units' \
  "$tmp/shared-expansion-fuel.err"
if "$root/bootstrap" --expansion-fuel 5000 --trace-expansion --check \
    "$root/examples/modules/object-unless-true.fw" >"$tmp/imported-expansion-fuel.out" \
    2>"$tmp/imported-expansion-fuel.err"; then
  echo 'imported object-language extension unexpectedly reset the compilation budget' >&2
  exit 1
fi
grep -Fq 'object-language expansion fuel exhausted after 5000/5000 units' \
  "$tmp/imported-expansion-fuel.err"
"$root/bootstrap" --trace-expansion --check "$root/examples/nested-open-when.fw" >"$tmp/nested-open-when.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/nested-open-when.out"
"$root/bootstrap" --trace-expansion --check "$root/examples/nested-open-let.fw" >"$tmp/nested-open-let.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/nested-open-let.out"
"$root/bootstrap" --trace-expansion --check "$root/examples/type-binder-open-if.fw" >"$tmp/type-binder-open-if.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/type-binder-open-if.out"
"$root/bootstrap" --trace-expansion --check "$root/examples/nested-open-tapp.fw" >"$tmp/nested-open-tapp.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/nested-open-tapp.out"
"$root/bootstrap" --trace-expansion --check "$root/examples/nested-open-fold.fw" >"$tmp/nested-open-fold.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/nested-open-fold.out"
"$root/bootstrap" --trace-expansion --check "$root/examples/nested-open-unfold.fw" >"$tmp/nested-open-unfold.out"
grep -Fq 'verified typed Exp result against host lowering' "$tmp/nested-open-unfold.out"

"$root/bootstrap" --trace-expansion "$root/examples/modules/generated-only-bool.fw" >"$tmp/generated-only-bool.out"
grep -Fq 'executing its checked typed Exp artifact' "$tmp/generated-only-bool.out"
grep -Fq 'object evaluator: decoded Boolean result' "$tmp/generated-only-bool.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/generated-only-bool.out"
"$root/bootstrap" --json "$root/examples/modules/generated-only-nested.fw" >"$tmp/generated-only-nested.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-only-nested.json"
grep -Fq '"result":"(Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))"' "$tmp/generated-only-nested.json"
"$root/bootstrap" --json "$root/examples/modules/generated-only-function-application.fw" >"$tmp/generated-only-function.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-only-function.json"
grep -Fq '"result":"(Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))"' "$tmp/generated-only-function.json"
"$root/bootstrap" --json "$root/examples/modules/generated-container-observer.fw" >"$tmp/generated-pair-observer.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-pair-observer.json"
grep -Fq '"result":"(Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))"' "$tmp/generated-pair-observer.json"
"$root/bootstrap" --json "$root/examples/modules/generated-pair-observation.fw" >"$tmp/generated-pair-observation.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-pair-observation.json"
grep -Fq '"result":"(fold (type-lambda' "$tmp/generated-pair-observation.json"
"$root/bootstrap" --json "$root/examples/modules/generated-pair-open-context.fw" >"$tmp/generated-pair-open-context.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-pair-open-context.json"
grep -Fq '"type":"(forall R:*.' "$tmp/generated-pair-open-context.json"
grep -Fq '"result":"(fold ' "$tmp/generated-pair-open-context.json"
"$root/bootstrap" --json "$root/examples/modules/generated-pair-application-open.fw" >"$tmp/generated-pair-application-open.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-pair-application-open.json"
grep -Fq '"type":"(forall R:*.' "$tmp/generated-pair-application-open.json"
grep -Fq '"result":"(fold ' "$tmp/generated-pair-application-open.json"
if "$root/bootstrap" --json --fuel 100 \
    "$root/examples/modules/generated-divergent-result.fw" \
    >"$tmp/generated-divergence.json" 2>"$tmp/generated-divergence.err"; then
  echo 'diverging generated fixpoint unexpectedly returned' >&2
  exit 1
fi
grep -Fq '"code":"E_GENERATED_RUNTIME_FUEL"' "$tmp/generated-divergence.err"
grep -Fq '"phase":"generated artifact evaluation"' "$tmp/generated-divergence.err"
grep -Fq '"limit":100' "$tmp/generated-divergence.err"
"$root/bootstrap" --json "$root/examples/modules/generated-list-observer.fw" >"$tmp/generated-list-observer.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-list-observer.json"
grep -Fq '"result":"(Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/generated-list-observer.json"
"$root/bootstrap" --json "$root/examples/modules/generated-only-open-context.fw" >"$tmp/generated-only-open-context.json"
grep -Fq '"artifact":"typed-exp"' "$tmp/generated-only-open-context.json"
grep -Fq '"result":"(Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/generated-only-open-context.json"
if "$root/bootstrap" --json --expansion-fuel 1000000 --fuel 0 \
    "$root/examples/modules/generated-only-bool.fw" >"$tmp/generated-runtime-fuel.json" \
    2>"$tmp/generated-runtime-fuel.err"; then
  echo 'zero runtime fuel unexpectedly evaluated a generated artifact' >&2
  exit 1
fi
grep -Fq '"code":"E_GENERATED_RUNTIME_FUEL"' "$tmp/generated-runtime-fuel.err"
grep -Fq '"phase":"generated artifact evaluation"' "$tmp/generated-runtime-fuel.err"
grep -Fq '"limit":0' "$tmp/generated-runtime-fuel.err"
if "$root/bootstrap" --json --expansion-fuel 0 --fuel 1000000 \
    "$root/examples/modules/generated-only-bool.fw" >"$tmp/generated-expansion-fuel.json" \
    2>"$tmp/generated-expansion-fuel.err"; then
  echo 'zero expansion fuel unexpectedly computed a generated handler' >&2
  exit 1
fi
grep -Fq '"code":"E_EXPANSION_FUEL"' "$tmp/generated-expansion-fuel.err"
if "$root/bootstrap" --emit-core "$root/examples/modules/generated-only-bool.fw" >"$tmp/generated-only-core.out" 2>"$tmp/generated-only-core.err"; then
  echo 'generated-only typed Exp unexpectedly claimed to emit a host core AST' >&2
  exit 1
fi
grep -Fq 'typed Exp rather than a host core AST' "$tmp/generated-only-core.err"

# A generated-only handler with a different Exp result index is rejected
# against the syntax declaration before any generated artifact can run.
if "$root/bootstrap" --json --check \
    "$root/examples/modules/generated-wrong-result-index.fw" \
    >"$tmp/generated-wrong-result-index.out" \
    2>"$tmp/generated-wrong-result-index.err"; then
  echo 'generated-only handler with the wrong Exp result index was accepted' >&2
  exit 1
fi
grep -Fq '"code":"E_COMPILE"' "$tmp/generated-wrong-result-index.err"
grep -Fq 'object syntax handler wrong-index-handler does not match this declaration' \
  "$tmp/generated-wrong-result-index.err"

"$root/bootstrap" --fuel 1000 "$root/examples/identity.fw" >"$tmp/fuel-identity.out"
grep -Fq '=> (lambda (x : (forall X:*. X)) x)' "$tmp/fuel-identity.out"
if "$root/bootstrap" --fuel 50 "$root/examples/fixpoint.fw" >"$tmp/fuel-fix.out" 2>"$tmp/fuel-fix.err"; then
  echo 'fuel-bounded fixpoint unexpectedly terminated' >&2
  exit 1
fi
grep -Fq 'evaluation fuel exhausted' "$tmp/fuel-fix.err"

"$root/bootstrap" --weak-head --fuel 1000 "$root/examples/identity.fw" >"$tmp/weak-head-identity.out"
grep -Fq '=> (lambda (x : (forall X:*. X)) x)' "$tmp/weak-head-identity.out"
if "$root/bootstrap" --weak-head --fuel 50 "$root/examples/fix-function-diverges.fw" >"$tmp/weak-head-fix.out" 2>"$tmp/weak-head-fix.err"; then
  echo 'weak-head fuel-bounded fixpoint unexpectedly terminated' >&2
  exit 1
fi
grep -Fq 'evaluation fuel exhausted' "$tmp/weak-head-fix.err"

"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/list-length-one.fw" >"$tmp/list-length-one.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/list-length-one.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/list-length-one.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/list-length.fw" >"$tmp/list-length-two.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/list-length-two.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/list-map-first.fw" >"$tmp/list-map-first.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/list-map-first.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/list-map-second.fw" >"$tmp/list-map-second.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/list-map-second.out"

"$root/bootstrap" --check "$root/examples/modules/list-filter-demo.fw" >"$tmp/list-filter-check.out"
grep -Fq ': (mu ' "$tmp/list-filter-check.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/list-filter-demo.fw" >"$tmp/list-filter.out"
grep -Fq '[(forall C:*. (C -> (C -> C)))])' "$tmp/list-filter.out"

"$root/bootstrap" --check "$root/examples/modules/query-demo.fw" >"$tmp/query-demo-check.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/query-demo-check.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/query-demo.fw" >"$tmp/query-demo.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/query-demo.out"

# Two public object-syntax libraries compose with the existing query runtime:
# the polymorphic query function uses a module-local Predicate alias, while
# let-one scopes `selected` into the independently authored pipeline syntax.
"$root/bootstrap" --check "$root/examples/modules/query-binding-client.fw" \
  >"$tmp/query-binding-check.out"
grep -Fq ': (mu (type-lambda ListRec:' "$tmp/query-binding-check.out"
grep -Fq '(forall C:*. (C -> (C -> C)))' "$tmp/query-binding-check.out"
"$root/bootstrap" --weak-head --fuel 100000 \
  "$root/examples/modules/query-binding-client.fw" >"$tmp/query-binding.out"
grep -Fq '[(forall C:*. (C -> (C -> C)))]' "$tmp/query-binding.out"
grep -Fq 'Λ(C : *). (lambda (yes : C) (lambda (no : C) yes))' \
  "$tmp/query-binding.out"
grep -Fq 'Λ(C : *). (lambda (yes : C) (lambda (no : C) no))' \
  "$tmp/query-binding.out"
if "$root/bootstrap" --check \
    "$root/examples/modules/query-binding-bad-predicate.fw" \
    >"$tmp/query-binding-bad.out" 2>"$tmp/query-binding-bad.err"; then
  echo 'query pipeline accepted a non-function predicate' >&2
  exit 1
fi
grep -Fq 'query-binding-bad-predicate.fw:5:5: function argument type mismatch' \
  "$tmp/query-binding-bad.err"

"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/indexed-expr-bool.fw" >"$tmp/indexed-expr-bool.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/indexed-expr-bool.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/indexed-expr-bool.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/indexed-expr-add.fw" >"$tmp/indexed-expr-add.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/indexed-expr-add.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/indexed-expr-add-even.fw" >"$tmp/indexed-expr-add-even.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/indexed-expr-add-even.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/indexed-expr-case-int.fw" >"$tmp/indexed-expr-case-int.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/indexed-expr-case-int.out"

if "$root/bootstrap" --check "$root/examples/unclosed-syntax.fw" >"$tmp/parse.out" 2>"$tmp/parse.err"; then
  echo 'unclosed syntax unexpectedly parsed' >&2
  exit 1
fi
grep -Fq 'line 1, column 1: unclosed parenthesis' "$tmp/parse.err"
if "$root/bootstrap" --check "$root/examples/unexpected-close.fw" >"$tmp/parse.out" 2>"$tmp/parse.err"; then
  echo 'unexpected close parenthesis unexpectedly parsed' >&2
  exit 1
fi
grep -Fq 'line 1, column 1: unexpected )' "$tmp/parse.err"

"$root/bootstrap" --fuel 1000 "$root/examples/modules/main.fw" >"$tmp/module.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/module.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module.out"
"$root/bootstrap" --check "$root/examples/modules/canonical-import-main.fw" >"$tmp/canonical-import.out"
grep -Fq ': (mu ' "$tmp/canonical-import.out"
"$root/bootstrap" --weak-head --fuel 10000 "$root/examples/modules/diamond-root.fw" >"$tmp/diamond-import.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/diamond-import.out"
"$root/bootstrap" --weak-head --fuel 10000 "$root/examples/modules/imported-name-shadowing.fw" >"$tmp/imported-name-shadowing.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/imported-name-shadowing.out"
"$root/bootstrap" --trace-expansion "$root/examples/modules/surface-main-if.fw" >"$tmp/module-surface-if.out"
grep -Fq 'Fωμi if expander: verified typed Exp result against host lowering' "$tmp/module-surface-if.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/module-surface-if.out"
"$root/bootstrap" --trace-expansion "$root/examples/modules/unless-syntax-demo.fw" >"$tmp/module-unless-syntax.out"
grep -Fq 'Fωμi if expander: verified typed Exp result against host lowering' "$tmp/module-unless-syntax.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/module-unless-syntax.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-unless-syntax.out"
if "$root/bootstrap" --check "$root/examples/modules/bad-syntax-no-match.fw" >"$tmp/module-syntax.err.out" 2>"$tmp/module-syntax.err"; then
  echo 'syntax rule with the wrong arity unexpectedly matched' >&2
  exit 1
fi
grep -Fq 'syntax unless does not match (unless choose-true)' "$tmp/module-syntax.err"
if "$root/bootstrap" --expansion-fuel 100 --check \
    "$root/examples/modules/bad-syntax-fuel.fw" >"$tmp/module-syntax-fuel.out" \
    2>"$tmp/module-syntax-fuel.err"; then
  echo 'recursive syntax expansion unexpectedly terminated' >&2
  exit 1
fi
grep -Fq 'syntax template expansion fuel exhausted after 100/100 units' \
  "$tmp/module-syntax-fuel.err"
if "$root/bootstrap" --check "$root/examples/modules/bad-syntax-fuel.fw" \
    >"$tmp/default-template-fuel.out" 2>"$tmp/default-template-fuel.err"; then
  echo 'recursive template unexpectedly bypassed its default rewrite limit' >&2
  exit 1
fi
grep -Fq 'syntax template expansion fuel exhausted after 10000/10000 units' \
  "$tmp/default-template-fuel.err"
if "$root/bootstrap" --expansion-fuel 12 --check \
    "$root/examples/modules/bad-syntax-fuel.fw" >"$tmp/shared-session-fuel.out" \
    2>"$tmp/shared-session-fuel.err"; then
  echo 'recursive module syntax ignored the shared expansion-session budget' >&2
  exit 1
fi
grep -Fq 'syntax template expansion fuel exhausted after 12/12 units' \
  "$tmp/shared-session-fuel.err"
if "$root/bootstrap" --expansion-fuel 12 --check \
    "$root/examples/modules/bad-syntax-fuel-import.fw" \
    >"$tmp/imported-template-fuel.out" 2>"$tmp/imported-template-fuel.err"; then
  echo 'an imported recursive template reset the compilation-session budget' >&2
  exit 1
fi
grep -Fq 'syntax template expansion fuel exhausted after 12/12 units' \
  "$tmp/imported-template-fuel.err"
"$root/bootstrap" --json --check "$root/examples/identity.fw" \
  >"$tmp/parser-nodes-measured.json"
root_parser_nodes=$(sed -n 's/.*"parser_nodes":\([0-9][0-9]*\).*/\1/p' \
  "$tmp/parser-nodes-measured.json")
root_parser_depth=$(sed -n 's/.*"parser_depth":\([0-9][0-9]*\).*/\1/p' \
  "$tmp/parser-nodes-measured.json")
"$root/bootstrap" --json --check --parser-nodes "$root_parser_nodes" \
  "$root/examples/identity.fw" >"$tmp/parser-nodes-exact.json"
grep -Fq '"status":"ok"' "$tmp/parser-nodes-exact.json"
if "$root/bootstrap" --json --check --parser-nodes "$((root_parser_nodes - 1))" \
    "$root/examples/identity.fw" >"$tmp/parser-nodes.out" \
    2>"$tmp/parser-nodes.err"; then
  echo 'root parser allocation unexpectedly exceeded its exact budget' >&2
  exit 1
fi
grep -Fq '"code":"E_PARSER_NODES_LIMIT"' "$tmp/parser-nodes.err"
"$root/bootstrap" --json --check --parser-depth "$root_parser_depth" \
  "$root/examples/identity.fw" >"$tmp/parser-depth-exact.json"
grep -Fq '"status":"ok"' "$tmp/parser-depth-exact.json"
if "$root/bootstrap" --json --check --parser-depth "$((root_parser_depth - 1))" \
    "$root/examples/identity.fw" >"$tmp/parser-depth-one-under.out" \
    2>"$tmp/parser-depth-one-under.err"; then
  echo 'root parser recursion unexpectedly exceeded its exact budget' >&2
  exit 1
fi
grep -Fq '"code":"E_PARSER_DEPTH_LIMIT"' "$tmp/parser-depth-one-under.err"
printf '((((((x))))))\n' >"$tmp/parser-depth.fw"
if "$root/bootstrap" --json --check --parser-depth 5 \
    "$tmp/parser-depth.fw" >"$tmp/parser-depth.out" 2>"$tmp/parser-depth.err"; then
  echo 'deep parser recursion unexpectedly bypassed its session limit' >&2
  exit 1
fi
grep -Fq '"code":"E_PARSER_DEPTH_LIMIT"' "$tmp/parser-depth.err"
"$root/bootstrap" --json --check "$root/examples/modules/main.fw" \
  >"$tmp/imported-parser-nodes-measured.json"
imported_parser_nodes=$(sed -n 's/.*"parser_nodes":\([0-9][0-9]*\).*/\1/p' \
  "$tmp/imported-parser-nodes-measured.json")
"$root/bootstrap" --json --check --parser-nodes "$imported_parser_nodes" \
  "$root/examples/modules/main.fw" >"$tmp/imported-parser-nodes-exact.json"
grep -Fq '"status":"ok"' "$tmp/imported-parser-nodes-exact.json"
if "$root/bootstrap" --json --check --parser-nodes "$((imported_parser_nodes - 1))" \
    "$root/examples/modules/main.fw" >"$tmp/imported-parser-nodes.out" \
    2>"$tmp/imported-parser-nodes.err"; then
  echo 'imported parser allocation unexpectedly exceeded its exact budget' >&2
  exit 1
fi
grep -Fq '"code":"E_PARSER_NODES_LIMIT"' "$tmp/imported-parser-nodes.err"
grep -Fq '"source":"'"$root"'/src/lib/prelude.fw"' \
  "$tmp/imported-parser-nodes.err"
"$root/bootstrap" --json --check "$root/examples/identity.fw" \
  >"$tmp/lexical-resolution-measured.json"
root_lexical_nodes=$(sed -n 's/.*"lexical_resolution_nodes":\([0-9][0-9]*\).*/\1/p' \
  "$tmp/lexical-resolution-measured.json")
"$root/bootstrap" --json --check --lexical-resolution-nodes "$root_lexical_nodes" \
  "$root/examples/identity.fw" >"$tmp/lexical-resolution-exact.json"
grep -Fq '"status":"ok"' "$tmp/lexical-resolution-exact.json"
if "$root/bootstrap" --json --check --lexical-resolution-nodes "$((root_lexical_nodes - 1))" \
    "$root/examples/identity.fw" >"$tmp/lexical-resolution.out" \
    2>"$tmp/lexical-resolution.err"; then
  echo 'root lexical resolution unexpectedly exceeded its exact budget' >&2
  exit 1
fi
grep -Fq '"code":"E_LEXICAL_RESOLUTION_LIMIT"' "$tmp/lexical-resolution.err"
"$root/bootstrap" --json --check "$root/examples/modules/main.fw" \
  >"$tmp/imported-lexical-resolution-measured.json"
imported_lexical_nodes=$(sed -n 's/.*"lexical_resolution_nodes":\([0-9][0-9]*\).*/\1/p' \
  "$tmp/imported-lexical-resolution-measured.json")
"$root/bootstrap" --json --check --lexical-resolution-nodes "$imported_lexical_nodes" \
  "$root/examples/modules/main.fw" >"$tmp/imported-lexical-resolution-exact.json"
grep -Fq '"status":"ok"' "$tmp/imported-lexical-resolution-exact.json"
if "$root/bootstrap" --json --check --lexical-resolution-nodes "$((imported_lexical_nodes - 1))" \
    "$root/examples/modules/main.fw" >"$tmp/imported-lexical-resolution.out" \
    2>"$tmp/imported-lexical-resolution.err"; then
  echo 'imported lexical resolution unexpectedly exceeded its exact budget' >&2
  exit 1
fi
grep -Fq '"code":"E_LEXICAL_RESOLUTION_LIMIT"' "$tmp/imported-lexical-resolution.err"
grep -Fq '"source":"'"$root"'/examples/modules/main.fw"' \
  "$tmp/imported-lexical-resolution.err"
"$root/bootstrap" --json --check "$root/examples/modules/unless-syntax-demo.fw" \
  >"$tmp/expansion-created-measured.json"
template_output_nodes=$(sed -n 's/.*"expansion_created_nodes":\([0-9][0-9]*\).*/\1/p' \
  "$tmp/expansion-created-measured.json")
"$root/bootstrap" --json --check --expansion-created-nodes "$template_output_nodes" \
  "$root/examples/modules/unless-syntax-demo.fw" >"$tmp/expansion-created-exact.json"
grep -Fq '"status":"ok"' "$tmp/expansion-created-exact.json"
if "$root/bootstrap" --json --check --expansion-created-nodes "$((template_output_nodes - 1))" \
    "$root/examples/modules/unless-syntax-demo.fw" >"$tmp/expansion-created.out" \
    2>"$tmp/expansion-created.err"; then
  echo 'template-generated syntax unexpectedly exceeded its exact budget' >&2
  exit 1
fi
grep -Fq '"code":"E_EXPANSION_CREATED_NODES_LIMIT"' "$tmp/expansion-created.err"
grep -Fq '"phase":"template expansion output"' "$tmp/expansion-created.err"
grep -Fq '"source":"'"$root"'/examples/modules/unless-syntax-demo.fw"' \
  "$tmp/expansion-created.err"
"$root/bootstrap" --json --check --normalization-fuel 170820 \
  "$root/examples/runtime-unfold-meter.fw" >"$tmp/runtime-unfold-check.json"
grep -Fq '"status":"ok"' "$tmp/runtime-unfold-check.json"
if "$root/bootstrap" --json --run --normalization-fuel 170820 \
    "$root/examples/runtime-unfold-meter.fw" >"$tmp/runtime-unfold-run.json" \
    2>"$tmp/runtime-unfold-run.err"; then
  echo 'runtime fold/unfold type equality bypassed the shared normalization budget' >&2
  exit 1
fi
grep -Fq '"code":"E_NORMALIZATION_LIMIT"' "$tmp/runtime-unfold-run.err"
grep -Fq '"consumed":170821' "$tmp/runtime-unfold-run.err"
"$root/bootstrap" --expansion-fuel 1 --check \
  "$root/examples/modules/template-budget-one.fw" >"$tmp/template-budget-one.out"
grep -Fq ': (forall A:*. (A -> A))' "$tmp/template-budget-one.out"
"$root/bootstrap" "$root/examples/modules/hygiene-syntax.fw" >"$tmp/module-hygiene.out"
grep -Fq '__syntax_fresh-temp_0' "$tmp/module-hygiene.out"
grep -Fq '__syntax_temp_1' "$tmp/module-hygiene.out"
grep -Fq '__syntax_temp_3' "$tmp/module-hygiene.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/module-hygiene.out"
"$root/bootstrap" --check "$root/examples/modules/repeated-fresh-hints.fw" >"$tmp/repeated-fresh-hints.out"
grep -Fq '__syntax_temp_0' "$tmp/repeated-fresh-hints.out"
grep -Fq '__syntax_temp_1' "$tmp/repeated-fresh-hints.out"
"$root/bootstrap" "$root/examples/modules/intentional-binding-syntax.fw" >"$tmp/module-intentional-binding.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-intentional-binding.out"
if "$root/bootstrap" --check "$root/examples/modules/implicit-binding-syntax.fw" >"$tmp/module-implicit-binding.out" 2>"$tmp/module-implicit-binding.err"; then
  echo 'implicit caller binding unexpectedly accepted' >&2
  exit 1
fi
grep -Fq 'must use the explicit (bind $name) descriptor' "$tmp/module-implicit-binding.err"
if "$root/bootstrap" --check "$root/examples/modules/bad-bind-target-syntax.fw" >"$tmp/module-bad-bind.out" 2>"$tmp/module-bad-bind.err"; then
  echo 'non-identifier bind target unexpectedly accepted' >&2
  exit 1
fi
grep -Fq 'bind target $name must be an identifier' "$tmp/module-bad-bind.err"
"$root/bootstrap" "$root/examples/modules/definition-site-syntax.fw" >"$tmp/definition-site-syntax.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/definition-site-syntax.out"
if "$root/bootstrap" --check "$root/examples/modules/nested-syntax-origin.fw" >"$tmp/nested-syntax-origin.out" 2>"$tmp/nested-syntax-origin.err"; then
  echo 'nested syntax mismatch unexpectedly expanded' >&2
  exit 1
fi
grep -Fq 'expansion trace: outer -> inner' "$tmp/nested-syntax-origin.err"
grep -Fq "$root/examples/modules/nested-syntax-origin.fw:4:9:" "$tmp/nested-syntax-origin.err"
grep -Fq "definitions: outer defined at $root/examples/modules/nested-syntax-origin.fw:3:3 -> inner defined at $root/examples/modules/nested-syntax-origin.fw:2:3" "$tmp/nested-syntax-origin.err"
grep -Fq "use sites: outer used at $root/examples/modules/nested-syntax-origin.fw:4:9 -> inner used at $root/examples/modules/nested-syntax-origin.fw:3:25" "$tmp/nested-syntax-origin.err"
if "$root/bootstrap" --check "$root/examples/modules/bad-syntax-typed-output.fw" >"$tmp/bad-syntax-output.out" 2>"$tmp/bad-syntax-output.err"; then
  echo 'ill-typed syntax expansion unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq "$root/examples/modules/bad-syntax-typed-output.fw:2:21 (expansion origin: bad defined at $root/examples/modules/bad-syntax-typed-output.fw:2:21 used at $root/examples/modules/bad-syntax-typed-output.fw:3:9): main: unbound term variable missing" \
  "$tmp/bad-syntax-output.err"
if "$root/bootstrap" --check "$root/examples/modules/nested-syntax-type-origin.fw" >"$tmp/nested-syntax-type-origin.out" 2>"$tmp/nested-syntax-type-origin.err"; then
  echo 'nested generated unbound variable unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq "$root/examples/modules/nested-syntax-type-origin.fw:2:25 (expansion origin: outer defined at $root/examples/modules/nested-syntax-type-origin.fw:3:25 used at $root/examples/modules/nested-syntax-type-origin.fw:4:9 -> inner defined at $root/examples/modules/nested-syntax-type-origin.fw:2:25 used at $root/examples/modules/nested-syntax-type-origin.fw:3:25): main: unbound term variable missing-inner" \
  "$tmp/nested-syntax-type-origin.err"
if "$root/bootstrap" --check "$root/examples/modules/nested-syntax-origin-client.fw" >"$tmp/imported-nested-syntax-origin.out" 2>"$tmp/imported-nested-syntax-origin.err"; then
  echo 'ill-typed imported nested syntax unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq "$root/examples/modules/nested-syntax-origin-lib.fw:2:25 (expansion origin: outer defined at $root/examples/modules/nested-syntax-origin-lib.fw:3:25 used at $root/examples/modules/nested-syntax-origin-client.fw:3:9 -> inner defined at $root/examples/modules/nested-syntax-origin-lib.fw:2:25 used at $root/examples/modules/nested-syntax-origin-lib.fw:3:25): main: unbound term variable missing-imported" \
  "$tmp/imported-nested-syntax-origin.err"
if "$root/bootstrap" --check "$root/examples/modules/caller-operand-origin.fw" >"$tmp/caller-operand-origin.out" 2>"$tmp/caller-operand-origin.err"; then
  echo 'unbound caller operand unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq "$root/examples/modules/caller-operand-origin.fw:3:19 (expansion origin: identity defined at $root/examples/modules/caller-operand-origin.fw:2:38 used at $root/examples/modules/caller-operand-origin.fw:3:9): main: unbound term variable missing" \
  "$tmp/caller-operand-origin.err"
if "$root/bootstrap" --check "$root/examples/modules/ill-typed-caller-operand-origin.fw" >"$tmp/ill-typed-caller-operand.out" 2>"$tmp/ill-typed-caller-operand.err"; then
  echo 'ill-typed caller operand unexpectedly typechecked' >&2
  exit 1
fi
grep -Fq "$root/examples/modules/ill-typed-caller-operand-origin.fw:6:7 (expansion origin: identity defined at $root/examples/modules/ill-typed-caller-operand-origin.fw:3:38 used at $root/examples/modules/ill-typed-caller-operand-origin.fw:5:5): main: function argument type mismatch" \
  "$tmp/ill-typed-caller-operand.err"
"$root/bootstrap" --check "$root/examples/modules/hygienic-origin-under-binders.fw" >"$tmp/hygienic-origin-under-binders.out"
grep -Fq '(lambda (__syntax_temp_0 :' "$tmp/hygienic-origin-under-binders.out"
grep -Fq ') temp)' "$tmp/hygienic-origin-under-binders.out"
"$root/bootstrap" --trace-expansion "$root/examples/modules/object-unless-true.fw" >"$tmp/object-unless-true.out"
grep -Fq 'Fωμi unless expander: verified typed Exp result against host lowering' "$tmp/object-unless-true.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/object-unless-true.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/object-unless-true.out"
"$root/bootstrap" --trace-expansion "$root/examples/modules/object-unless-false.fw" >"$tmp/object-unless-false.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/object-unless-false.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/object-unless-false.out"
if "$root/bootstrap" --check "$root/examples/modules/bad-object-unless.fw" >"$tmp/object-unless-bad.out" 2>"$tmp/object-unless-bad.err"; then
  echo 'forged object-language syntax output unexpectedly accepted' >&2
  exit 1
fi
grep -Fq 'object-language expansion disagrees with explicit core' "$tmp/object-unless-bad.err"
"$root/bootstrap" --check "$root/examples/modules/typed-object-function.fw" >"$tmp/typed-object-function.out"
grep -Fq '(lambda (flag : (forall C:*. (C -> (C -> C)))) flag)' "$tmp/typed-object-function.out"
grep -Fq '((forall C:*. (C -> (C -> C))) -> (forall C:*. (C -> (C -> C))))' "$tmp/typed-object-function.out"
if "$root/bootstrap" --check "$root/examples/modules/bad-typed-object-function.fw" >"$tmp/bad-typed-object-function.out" 2>"$tmp/bad-typed-object-function.err"; then
  echo 'object syntax accepted an operand with the wrong declared type' >&2
  exit 1
fi
grep -Fq 'inferred type' "$tmp/bad-typed-object-function.err"
"$root/bootstrap" --trace-expansion "$root/examples/modules/typed-object-type-argument.fw" >"$tmp/typed-object-type-argument.out"
grep -Fq 'typed-identity expander: verified typed Exp result against host lowering' "$tmp/typed-object-type-argument.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/typed-object-type-argument.out"
if "$root/bootstrap" --check "$root/examples/modules/bad-typed-object-kind.fw" >"$tmp/bad-typed-object-kind.out" 2>"$tmp/bad-typed-object-kind.err"; then
  echo 'object syntax accepted a type argument at the wrong kind' >&2
  exit 1
fi
grep -Fq 'type argument $A has kind (* -> *), expected *' "$tmp/bad-typed-object-kind.err"
"$root/bootstrap" --check "$root/examples/modules/typed-object-open-term-context.fw" >"$tmp/typed-object-open-term-context.out"
grep -Fq '(lambda (outer :' "$tmp/typed-object-open-term-context.out"
grep -Fq '(lambda (inner :' "$tmp/typed-object-open-term-context.out"
"$root/bootstrap" --check "$root/examples/modules/typed-object-open-type-context.fw" >"$tmp/typed-object-open-type-context.out"
grep -Fq '(forall A:*. (A -> A))' "$tmp/typed-object-open-type-context.out"
"$root/bootstrap" --check "$root/examples/modules/object-let-binding-client.fw" >"$tmp/object-let-binding-client.out"
grep -Fq '(forall A:*. ((A -> A) -> (A -> A)))' "$tmp/object-let-binding-client.out"
grep -Fq '(lambda (outer_0 :' "$tmp/object-let-binding-client.out"
if "$root/bootstrap" --check "$root/examples/modules/bad-object-let-binding-body.fw" >"$tmp/bad-object-let-binding-body.out" 2>"$tmp/bad-object-let-binding-body.err"; then
  echo 'binding operand accepted a body with the wrong declared type' >&2
  exit 1
fi
grep -Fq 'expected (forall C:*. (C -> (C -> C)))' "$tmp/bad-object-let-binding-body.err"
if "$root/bootstrap" --check "$root/examples/modules/bad-object-let-binding-name.fw" >"$tmp/bad-object-let-binding-name.out" 2>"$tmp/bad-object-let-binding-name.err"; then
  echo 'binding operand accepted a non-identifier binding name' >&2
  exit 1
fi
grep -Fq 'binding syntax let-one requires an identifier' "$tmp/bad-object-let-binding-name.err"
"$root/bootstrap" --check "$root/examples/modules/object-syntax-composition-client.fw" >"$tmp/object-syntax-composition.out"
grep -Fq '(forall A:*. ((forall C:*. (C -> (C -> C))) -> (A -> A)))' "$tmp/object-syntax-composition.out"
grep -Fq 'flag_0' "$tmp/object-syntax-composition.out"
"$root/bootstrap" --check "$root/examples/modules/object-syntax-reverse-composition-client.fw" >"$tmp/object-syntax-reverse-composition.out"
grep -Fq '(forall A:*. ((forall C:*. (C -> (C -> C))) -> (A -> A)))' "$tmp/object-syntax-reverse-composition.out"
"$root/bootstrap" --check "$root/examples/modules/object-syntax-helper-collision.fw" >"$tmp/object-syntax-helper-collision.out"
grep -Fq '(forall A:*. ((forall C:*. (C -> (C -> C))) -> ((forall C:*. (C -> (C -> C))) -> ((forall C:*. (C -> (C -> C))) -> (A -> A)))))' \
  "$tmp/object-syntax-helper-collision.out"
"$root/bootstrap" --check "$root/examples/modules/object-syntax-list-result.fw" >"$tmp/object-syntax-list-result.out"
grep -Fq '(forall Result:*. (((forall C:*. (C -> (C -> C))) -> (Result -> Result)) -> (Result -> Result)))' "$tmp/object-syntax-list-result.out"
"$root/bootstrap" --check "$root/examples/modules/object-syntax-pair-result.fw" >"$tmp/object-syntax-pair-result.out"
grep -Fq '(forall Result:*. (((forall C:*. (C -> (C -> C))) -> ((forall C:*. (C -> (C -> C))) -> Result)) -> Result))' "$tmp/object-syntax-pair-result.out"
"$root/bootstrap" --check "$root/examples/modules/main.fw" >"$tmp/module-check.out"
if grep -Fq '=>' "$tmp/module-check.out"; then
  echo 'module --check unexpectedly evaluated its main expression' >&2
  exit 1
fi
"$root/bootstrap" --fuel 1000 "$root/examples/modules/shadowing.fw" >"$tmp/module-shadow.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-shadow.out"

"$root/bootstrap" --fuel 1000 "$root/examples/modules/maybe-some.fw" >"$tmp/module-maybe-some.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/module-maybe-some.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-maybe-some.out"
"$root/bootstrap" --fuel 1000 "$root/examples/modules/maybe-none.fw" >"$tmp/module-maybe-none.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/module-maybe-none.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/module-maybe-none.out"

"$root/bootstrap" --fuel 1000 "$root/examples/modules/data-color-red.fw" >"$tmp/module-data-color-red.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-data-color-red.out"
"$root/bootstrap" --fuel 1000 "$root/examples/modules/data-color-blue.fw" >"$tmp/module-data-color-blue.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/module-data-color-blue.out"
"$root/bootstrap" --fuel 1000 "$root/examples/modules/data-maybe-some.fw" >"$tmp/module-data-maybe-some.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-data-maybe-some.out"
"$root/bootstrap" --fuel 1000 "$root/examples/modules/data-maybe-none.fw" >"$tmp/module-data-maybe-none.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/module-data-maybe-none.out"
"$root/bootstrap" --check "$root/examples/modules/data-list-nil.fw" >"$tmp/module-data-list-nil-check.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/module-data-list-nil-check.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/data-list-nil.fw" >"$tmp/module-data-list-nil.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/module-data-list-nil.out"
"$root/bootstrap" --check "$root/examples/modules/data-list-cons.fw" >"$tmp/module-data-list-cons-check.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/module-data-list-cons-check.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/data-list-cons.fw" >"$tmp/module-data-list-cons.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/module-data-list-cons.out"
"$root/bootstrap" --check "$root/examples/modules/data-recursive-binder-name.fw" >"$tmp/module-data-recursive-binder-name.out"
grep -Fq ': (mu ' "$tmp/module-data-recursive-binder-name.out"
"$root/bootstrap" --check "$root/examples/modules/data-tree-node.fw" >"$tmp/module-data-tree-check.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/module-data-tree-check.out"
"$root/bootstrap" --weak-head --fuel 100000 "$root/examples/modules/data-tree-node.fw" >"$tmp/module-data-tree-node.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/module-data-tree-node.out"
"$root/bootstrap" --check "$root/examples/modules/data-binder-capture.fw" >"$tmp/module-data-binder-capture.out"

expect_module_failure() {
  file=$1
  expected=$2
  if "$root/bootstrap" --check "$root/examples/modules/$file" >"$tmp/module-failure.out" 2>"$tmp/module-failure.err"; then
    echo "$file unexpectedly loaded" >&2
    exit 1
  fi
  grep -Fq "$expected" "$tmp/module-failure.err"
}

expect_module_failure duplicate.fw 'duplicate declaration flag'
expect_module_failure duplicate-type.fw 'duplicate type declaration Flag'
expect_module_failure import-conflict-parent.fw 'duplicate declaration shared'
expect_module_failure type-term-name-collision.fw 'type and term declarations share the name Flag'
expect_module_failure bad-alias-kind.fw 'type declaration kind mismatch: Identity'
expect_module_failure data-empty.fw 'data declaration must have at least one constructor'
expect_module_failure data-unknown-field.fw 'type declaration Bad: unbound type variable Unknown'
expect_module_failure data-recursive-wrong-parameter.fw 'recursive field must be written (rec A)'
expect_module_failure unknown-alias.fw 'unbound type variable UnknownType'
expect_module_failure unknown-name.fw 'unbound term variable missing'
expect_module_failure list-filter-bad-predicate.fw 'application expects a function'
expect_module_failure indexed-expr-bad-index.fw 'declaration bad-index: type mismatch'
expect_module_failure indexed-expr-bad-add-child.fw 'declaration bad-add: function argument type mismatch'
expect_module_failure missing-import.fw 'not-found.fw'
expect_module_failure malformed-import-parent.fw 'malformed-import-child.fw: line 2, column 3: unclosed parenthesis'
expect_module_failure cycle-a.fw 'cyclic module import'

"$root/bootstrap" "$root/examples/capture-term.fw" >"$tmp/capture-term.out"
grep -Fq '=> (lambda (y : (forall A:*. A)) (lambda (y_0 : (forall A:*. A)) y))' "$tmp/capture-term.out"

"$root/bootstrap" --check "$root/examples/capture-type.fw" >"$tmp/capture-type.out"
grep -Fq 'forall Y_0:*. Y' "$tmp/capture-type.out"

"$root/bootstrap" "$root/examples/fold-unfold.fw" >"$tmp/fold-unfold.out"
grep -Fq '=> (lambda (id : (forall B:*. (B -> B))) id)' "$tmp/fold-unfold.out"

"$root/bootstrap" "$root/examples/let-identity.fw" >"$tmp/let-identity.out"
grep -Fq ': (forall B:*. (B -> B))' "$tmp/let-identity.out"
grep -Fq '=> (Λ(B : *). (lambda (x : B) x))' "$tmp/let-identity.out"
"$root/bootstrap" --trace-expansion --check "$root/examples/let-identity.fw" >"$tmp/let-expansion-trace.out"
grep -Fq 'Fωμi let expander: verified typed Exp result against host lowering' "$tmp/let-expansion-trace.out"
"$root/bootstrap" --trace-expansion "$root/examples/let-bool.fw" >"$tmp/let-bool.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/let-bool.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/let-bool.out"
"$root/bootstrap" --check "$root/examples/let-bool-identity.fw" >"$tmp/let-bool-identity.out"
grep -Fq '((forall C:*. (C -> (C -> C))) -> (forall C:*. (C -> (C -> C))))' "$tmp/let-bool-identity.out"
"$root/bootstrap" --expansion-fuel 1000000 --trace-expansion --check "$root/examples/let-identity.fw" >"$tmp/let-expansion-budget.out"
grep -Fq 'Fωμi let expander: verified typed Exp result against host lowering' "$tmp/let-expansion-budget.out"
if "$root/bootstrap" --expansion-fuel 0 --check "$root/examples/let-identity.fw" >"$tmp/expansion-fuel.out" 2>"$tmp/expansion-fuel.err"; then
  echo 'zero-budget object-language expansion unexpectedly completed' >&2
  exit 1
fi
grep -Fq 'expansion fuel exhausted' "$tmp/expansion-fuel.err"
if "$root/bootstrap" --expansion-fuel -1 --check "$root/examples/let-identity.fw" >"$tmp/expansion-fuel.out" 2>"$tmp/expansion-fuel.err"; then
  echo 'negative expansion fuel unexpectedly accepted' >&2
  exit 1
fi
grep -Fq 'error: --expansion-fuel expects a nonnegative integer' \
  "$tmp/expansion-fuel.err"

"$root/bootstrap" --trace-expansion "$root/examples/if-true.fw" >"$tmp/if-expansion.out"
grep -Fq 'Fωμi if expander: verified typed Exp result against host lowering' "$tmp/if-expansion.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/if-expansion.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/if-expansion.out"
"$root/bootstrap" --trace-expansion "$root/examples/when-true.fw" >"$tmp/when-expansion-true.out"
grep -Fq 'Fωμi when expander: verified typed Exp result against host lowering' "$tmp/when-expansion-true.out"
grep -Fq 'Fωμi object evaluator: decoded Boolean result' "$tmp/when-expansion-true.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/when-expansion-true.out"
"$root/bootstrap" --trace-expansion "$root/examples/when-false.fw" >"$tmp/when-expansion-false.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/when-expansion-false.out"
"$root/bootstrap" --trace-expansion "$root/examples/nested-if.fw" >"$tmp/nested-if.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) yes)))' "$tmp/nested-if.out"
"$root/bootstrap" --trace-expansion "$root/examples/let-nested-if.fw" >"$tmp/let-nested-if.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/let-nested-if.out"
"$root/bootstrap" --trace-expansion "$root/examples/application-nested-when.fw" >"$tmp/application-nested-when.out"
grep -Fq 'Fωμi nested expander: verified typed Exp result against host lowering' "$tmp/application-nested-when.out"
grep -Fq '=> (Λ(C : *). (lambda (yes : C) (lambda (no : C) no)))' "$tmp/application-nested-when.out"
if "$root/bootstrap" --check "$root/examples/bad-if-under-type-binder.fw" >"$tmp/bad-if-type-binder.out" 2>"$tmp/bad-if-type-binder.err"; then
  echo 'ill-typed nested extension under a type binder unexpectedly passed' >&2
  exit 1
fi
grep -Fq 'if condition: expected a Bool expression' "$tmp/bad-if-type-binder.err"

"$root/bootstrap" "$root/examples/let-apply.fw" >"$tmp/let-apply.out"
grep -Fq ': (forall C:*. (C -> (C -> C)))' "$tmp/let-apply.out"

"$root/bootstrap" "$root/examples/let-lambda-apply.fw" >"$tmp/let-lambda-apply.out"
grep -Fq ': ((forall C:*. (C -> (C -> C))) -> (forall C:*. (C -> (C -> C))))' "$tmp/let-lambda-apply.out"

"$root/bootstrap" "$root/examples/let-lambda-call.fw" >"$tmp/let-lambda-call.out"
grep -Fq ': ((forall C:*. (C -> (C -> C))) -> (forall C:*. (C -> (C -> C))))' "$tmp/let-lambda-call.out"

test "$("$root/bootstrap" --is-abstraction "$root/examples/abstraction.fw")" = true
test "$("$root/bootstrap" --is-abstraction "$root/examples/application.fw")" = false
"$root/bootstrap" --quote-roundtrip "$root/examples/roundtrip-binders.fw" >"$tmp/roundtrip.out"
grep -Fq '(lambda (_q0 : A) (lambda (_q1 : A) _q1))' "$tmp/roundtrip.out"
grep -Fq '(_q1 : A)' "$tmp/roundtrip.out"

expect_failure() {
  file=$1
  expected=$2
  if "$root/bootstrap" --check "$root/examples/$file" >"$tmp/failure.out" 2>"$tmp/failure.err"; then
    echo "$file unexpectedly typechecked" >&2
    exit 1
  fi
  if ! grep -Fq "$expected" "$tmp/failure.err"; then
    echo "$file failed for an unexpected reason:" >&2
    cat "$tmp/failure.err" >&2
    exit 1
  fi
}

expect_failure illtyped-application.fw 'function argument type mismatch'
expect_failure bad-if-condition.fw 'if condition must have type Bool'
expect_failure bad-if-branches.fw 'if branches must have the same type'
expect_failure wrong-kind-application.fw 'type application argument has the wrong kind'
expect_failure bad-fold.fw 'fold payload type mismatch'
expect_failure bad-unfold.fw 'unfold expects a value of the corresponding recursive type'
expect_failure bad-let-application.fw 'application expects a function'

"$root/bootstrap" --check "$root/examples/tapp-higher-kind.fw" >"$tmp/tapp-higher-kind.out"
grep -Fq ': ((forall A:*. A) -> (forall A:*. A))' "$tmp/tapp-higher-kind.out"

sh "$root/tests/external_walkthrough.sh" "$root/bootstrap"

echo 'All example checks passed.'
