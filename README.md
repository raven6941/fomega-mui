# Fωμi exploratory language

This is an OCaml bootstrap implementation of the core calculus from Matt
Brown's 2017 dissertation, *Typed Self-Applicable Meta-Programming*. The goal is
to explore a small typed core whose typed self-representations can eventually
support user-defined language features.

The implementation uses ordinary, tagged OCaml algebraic data types for kinds,
types, and terms. The object-language kind checker and type checker are explicit;
the host type system does not decide whether object-language terms are valid.
The checker uses capture-avoiding operations over its named AST; the P0 binding
regressions and their current invariants are documented in
[`docs/binding-invariants.md`](docs/binding-invariants.md).

## Repository layout

The OCaml compiler and trusted core live in [`src/core/`](src/core/). Reusable
Fωμi modules, including the List, Maybe, query, and public syntax libraries, live
in [`src/lib/`](src/lib/). Runnable clients and negative fixtures remain in
[`examples/`](examples/), while regression harnesses and independent reference
models live in [`tests/`](tests/). Module imports are resolved relative to the
importing file, so examples refer to reusable modules through paths such as
`../../src/lib/list-lib.fw`. The host-provided `builtin:typed-exp` modules remain
part of the bootstrap core. See [`docs/project-layout.md`](docs/project-layout.md)
for the boundary and exceptions.

## Current core

The checker and evaluator implement:

- System Fω kinds, polymorphic terms, type operators, and type-level β-reduction.
- Iso-recursive types `μ F A` and term forms `fold F A e` / `unfold F A e`.
- The intensional `Typecase` type operator for arrow, universal, and recursive
  types, including its quantified-type capture side condition.
- The paper's derived `fix` combinator, accepted as source sugar and expanded
  into `fold` and `unfold` terms. `fix` is not a primitive calculus construct.

For native call-by-value execution, the derived expansion delays recursive
function calls under a lambda (and under leading universal type abstractions).
This supports terminating function recursion such as list traversals. A
`fix` annotation that is not function-valued can still diverge immediately
under call-by-value; recursive data computations should put `fix` around a
function that consumes the data.

The core reader accepts one S-expression term per file. The CLI also accepts
partial modules with relative imports, typed term definitions, and a final
`main` expression. Modules support kind-checked type aliases, ordered
nonrecursive term definitions, and a restricted parameterized sum `data`
declaration lowered by the host loader to checked Church encodings. Modules
also support bounded first-order syntax templates with explicit fresh-name
markers and a narrow `(syntax-object ...)` form for object-language handlers.
The legacy form accepts two closed `Bool` arguments and requires a
host-compiled reference expansion. The typed `syntax-object/v1` protocol also
supports `(generated-only)`: its checked typed `Exp` is reported and evaluated
without a reference template for Church `Bool` results. See
[`docs/library-data-syntax.md`](docs/library-data-syntax.md) and
`examples/modules/main.fw`. Recursive/indexed type declarations and syntax
declarations beyond these restricted forms are not implemented. The module
term definitions are nonrecursive and remain as call-by-name references in
runtime code instead of being expanded at each use. A referenced definition is
evaluated when its value is needed; repeated references recompute it, and
unused definitions are not evaluated. This keeps ordinary library composition
within the lexical-resolution budget while preserving the prior substitution
semantics. Core-only module mains keep those references shared; contextual
surface elaboration still closes/substitutes definitions when required, and
that work remains charged to `--substitution-fuel`. Compile-time syntax
templates still receive closed definition values. The module
libraries also include an ordinary `List` query pipeline composed from
filtering and mapping; see
[docs/library-query.md](docs/library-query.md). A client composes the query
runtime with a typed pipeline syntax library and a scoped binding library via
the public object-syntax API; see
[docs/library-query-binding-demo.md](docs/library-query-binding-demo.md).
Examples:

```sh
make
./bootstrap examples/identity.fw
./bootstrap examples/typecase.fw
./bootstrap --check examples/fixpoint.fw
./bootstrap --trace-expansion --check examples/let-identity.fw
./bootstrap --exe /tmp/answer examples/if-true.fw && /tmp/answer
./bootstrap --exe /tmp/io-bind examples/native-io-bind-demo.fw && /tmp/io-bind
./bootstrap --emit-c /tmp/answer.c examples/if-false.fw
cc -std=c11 /tmp/answer.c -o /tmp/answer
/tmp/answer || test $? -eq 1
```

The CLI elaborates the seven core term forms plus `let`, `if`, and `when`
through one context-aware traversal. It carries type expectations through
application domains, binders, recursive payloads, and `let` bodies while
constructing typed `Exp` representations and checking them against the
explicit core. Module `main` and definition bodies containing contextual
surface forms use this traversal and resolve module type aliases in annotations;
core-only definition bodies retain the direct core parser path. A host API can
register a surface rewrite which the traversal expands recursively under term
and type binders;
the regression extension `choose` exercises application, type application,
fold/unfold, derived `fix`, arbitrary `let` bodies, and module definition/main
positions through one shared test callback. These host rewrites are not yet
object-language-defined language libraries. Imported modules can also
define a Fω handler for a two-argument
`syntax-object` form over closed Booleans. Its `Exp Bool` result is checked
against a host-compiled reference, then the CLI uses the object-language
evaluator and checked Boolean decoder for the runtime result. Other result
types still use host-lowered core; a general `Exp` unquoter and module object
syntax under binders are not implemented. See
[`docs/object-language-syntax-modules.md`](docs/object-language-syntax-modules.md).

`--expansion-fuel STEPS FILE` bounds object-language `Exp` evaluation and
syntax-template rewrite steps with separate per-phase counters shared across
the compilation session, including nested handlers and imported modules.
Diagnostics identify the exhausted phase and consumed/allowed units.
Without the option, object-language expansion defaults to 1,000,000 visits and
template expansion retains its 10,000-step limit. Runtime fuel is separate;
parsing and type checking do not yet use these budgets. See
[`docs/resource-accounting.md`](docs/resource-accounting.md) for the measured
scope and current limits.

Evaluation uses full β-reduction and therefore may not terminate for programs
using `fix`. `--check` checks a program without evaluating it. Use
`--fuel STEPS FILE` to bound full evaluation. The budget counts visited term
nodes, including work after substitution, and reports a fuel error when it
reaches zero. For example:

```sh
./bootstrap --fuel 50 examples/fixpoint.fw
```

Use `--weak-head --fuel STEPS FILE` for bounded leftmost weak-head evaluation.
It leaves arguments and lambda bodies unevaluated until demanded, which lets
recursive library functions run without normalizing beneath every binder. The
default remains full β-reduction. For example, the imported list library uses
`fix` to compute length parity:

```sh
./bootstrap --weak-head --fuel 100000 examples/modules/list-length-one.fw
./bootstrap --weak-head --fuel 100000 examples/modules/list-length.fw
```

CLI flags are composable and may appear in any order. `--json` emits a single
JSON success record on stdout and a JSON error record on stderr; usage errors
exit with status 2, while compile/runtime failures exit with status 1. Check
records include `status`, `mode`, `file`, `type`, and `program`; run records
also include `result`. Resource-limit failures include a stable error code, phase,
consumed work units, and limit. The `program` field remains the human-readable
term rendering. `--emit-core` prints the checked, fully elaborated core as a
parser-compatible S-expression, with no module declarations or source macros.
The JSON form uses mode `emit-core` and a `core` field alongside the normalized
type. That output can be saved as a `.fw` term and passed back to `--check`.
`--emit-c PATH` writes the initial native C artifact; `--exe PATH` compiles and
links it through the executable named by `CC` (default `cc`). Entrypoints may
return Church `Bool` or `IO Unit`. Native Bool true exits 0 and false exits 1;
an `IO Unit` action runs once and exits 0 on success. The runner instantiates
the action at `R = Unit`, supplies the Unit identity continuation, and discards
the Unit result. Runtime fuel and the 1,024-call stack limit bound execution.
[`src/lib/io-lib.fw`](src/lib/io-lib.fw) defines `Unit`, `Bool`, a CPS-encoded
`IO A`, and ordinary object-language `return`/`bind` functions. Its `run`
applies the action to the identity continuation. Import `string-lib.fw` after
this library and then import `builtin:runtime/v1`; that interface provides
`writeBool : Bool -> IO Unit`
and `writeString : String -> IO Unit`. [`src/lib/string-lib.fw`](src/lib/string-lib.fw)
defines `Byte` as a Church natural and `String` as a Church list of bytes.
Source literals use a native representation that implements the same typed
list eliminator; escapes include `\\`, `\"`, `\n`,
`\r`, `\t`, and `\0`. Literals are limited to 1 MiB. `writeString` emits exact
UTF-8 bytes, including embedded NUL, and also accepts ordinary Church-list
values. `src/lib/console-lib.fw` defines
`writeLine` as an ordinary library composition. Constructing either action is
pure; an `IO Unit` entrypoint executes it, and replay repeats its output.
[`src/lib/string-ops-lib.fw`](src/lib/string-ops-lib.fw) adds pure object-language
byte arithmetic/comparison and string length, equality, prefix, reverse, take,
and drop operations. Church naturals make arithmetic proportional to the
numeric value. Reverse copies suffixes with repeated appends; prefix checks
revisit suffixes, and equality performs two prefix checks. These costs grow
quickly with string length, so the definitions are correctness-first library
operations for small values, not a fast scanner for large source files.
[`src/lib/bytes-lib.fw`](src/lib/bytes-lib.fw) exposes the typed native
`foldBytesLeft : forall State. String -> (State -> Byte -> State) -> State -> State`
and `byteEqualNative : Byte -> Byte -> Bool` from `builtin:bytes/v1`. The fold
visits UTF-8 bytes in order with a native loop and bounded per-byte call depth,
so an ordinary object-language state transition can scan source text without
building a recursive call chain. The runtime checks the text encoding and 1
MiB limit, and charges fuel for each byte. It also accepts strings built with
the Church library constructors. `byteEqualNative` compares bounded byte
values directly; the pure `byteEqual` remains available for compile-time and
interpreted object-language use. The fold itself is pure: an IO action stored
in its state remains deferred until the program runs that action.
Native runtime primitives are available to `--exe`, not `--run`.
`file-lib.fw` also exposes `canonicalizePath` and `pathEqualNative` through
`builtin:filesystem/v1`. Canonicalization resolves existing paths and returns
an error value on failure. `pathEqualNative` compares path-string bytes exactly,
charging fuel for each compared byte; canonicalize both operands first when
checking filesystem path identity.
[`src/lib/index-lib.fw`](src/lib/index-lib.fw) defines a Church-natural
`Index` type and imports `builtin:index/v1` for compact native zero,
successor, equality, and limit operations. Values range from 0 through
1,048,577, enough for one-based positions in a 1 MiB source. Successor at the
limit fails with a bounded runtime error. The tagged native values preserve
the Church eliminator behavior, but the optimized operations are native-only;
the ABI import validates the `Index` and `Bool` encodings. The byte-boundary
example counts 255 and 256 input bytes through `foldBytesLeft` using an
ordinary Fωμi callback. The one-megabyte counting check uses
`--fuel 10000000`; the default fuel is intentionally lower.
[`src/lib/text-lib.fw`](src/lib/text-lib.fw) exposes the generic native
`sliceString : String -> Index -> Index -> String` operation. It uses half-open
byte ranges, accepts only UTF-8 code-point boundaries, and preserves the exact
source bytes. It works with native literals and Church-constructed strings,
with a 1 MiB limit and fuel proportional to the bytes scanned and copied.
`examples/native-text-slice.fw` exercises empty, multibyte middle, and full
spans plus a constructed string; negative examples cover reversed ranges and
splitting a code point. The ABI has no parser-specific behavior: the object-language
reader decides which spans to extract.
[`src/lib/sexp-reader-lib.fw`](src/lib/sexp-reader-lib.fw) defines an ordinary
iso-recursive `SExp` data type with atom, string, and list cases, plus typed
constructors and eliminators. `examples/sexp-constructors.fw` exercises those
cases entirely in Fωμi. This is the data model for the self-hosted reader; it
does not parse source text yet. `sexpBytesOfString` converts a generic String
to the reader's byte-list representation through the ordinary String
eliminator; the native demo checks the atom payload length. The separate
native-only `sexp-reader-native-lib.fw` adds `sexpBytesOfSpan`, composing
generic UTF-8 slicing with that byte-list representation; its demo checks the
resulting span length. The first `sexp-lexer-lib.fw` slice scans bytes with the
generic ordered fold and counts whitespace-delimited atoms, quoted strings,
and parenthesis tokens in object-language code. Quoted strings shield
whitespace and parentheses, and escaped quotes do not close them. A companion
span scan retains start/stop byte indices, and `scanSExpTokenSpans` reverses
the accumulator to return source order. Native demos check an escaped-string
span and the order of adjacent atom spans. Escape validity and AST construction
remain later reader steps. The object-language nesting validator makes one
ordered byte pass, ignores parentheses inside quoted strings, and rejects
unmatched closes or unclosed lists; its native demo checks nested input and an
unmatched close. It is a Boolean building block, not yet the full reader. The
follow-up outcome API classifies final states as success, unexpected close,
unterminated string, or unclosed list. Its demo checks the unexpected-close
scan result and each final-state category. These results do not yet include
source locations; invalid-escape validation and AST construction also remain
later reader steps. The lexer uses its own
`SExpList` representation so it
can be composed with the IO and file libraries despite their current separate
Boolean definitions; `examples/sexp-file-composition.fw` keeps that integration
check in CI. [`src/lib/sexp-builder-lib.fw`](src/lib/sexp-builder-lib.fw)
adds an object-language construction state with a current form list and a stack
of parent lists. Its begin/finish operations build nested list nodes using the
existing `SExp` constructors; `examples/sexp-ast-builder.fw` constructs and
inspects a nested list with one atom, and CI builds and runs it as a native
executable. A first source-scanning path now wires the lexer into the span
consumer.
[`src/lib/sexp-span-reader-lib.fw`](src/lib/sexp-span-reader-lib.fw) consumes
source-ordered `SExpSpan` values, slices the original string, and feeds atom and
parenthesis tokens into the builder. Its `readSExpSource` function composes the
object-language byte scanner, span slicing, and AST builder without a
parser-specific runtime primitive. The object-language string decoder now
handles `\\`, `\"`, `\n`, `\r`, `\t`, and `\0`; unknown escapes fail the
reader state. `examples/sexp-span-ast-reader.fw` scans `(item)` and a quoted
string from source, checks nested forms and final stack state, verifies newline
decoding, and rejects an unsupported escape. Its typed
`readSExpSourceOutcome` API preserves the first error category and byte offset
for unexpected closing parentheses, unclosed lists, unterminated strings,
CR/LF newlines in strings, and invalid escapes. The native demo checks these five
diagnostics at their expected byte offsets (including a nonzero offset for an
unexpected close) as well as a successful read. The composed
reader typechecks under the default lexical-resolution limit. CI builds and
runs it natively with bounded `--fuel 100000000`.
[`src/lib/sexp-diagnostic-lib.fw`](src/lib/sexp-diagnostic-lib.fw)
defines source positions and typed error categories for unmatched parentheses,
unterminated or newline-containing strings, invalid escapes, unexpected EOF,
and trailing input. [`src/lib/sexp-source-position-lib.fw`](src/lib/sexp-source-position-lib.fw)
maps byte offsets to 1-based line and column values using the generic byte fold.
[`src/lib/sexp-located-reader-lib.fw`](src/lib/sexp-located-reader-lib.fw)
wraps typed reader failures with those positions. The native
`examples/sexp-source-position.fw` checks a multiline unexpected-close error at
line 2, column 2; both the offset reader and located wrapper are exercised in
CI. Comparison against a pinned bootstrap-parser corpus remains future work.
[`src/lib/list-lib.fw`](src/lib/list-lib.fw) imports and re-exports the
Church-encoded sequence in [`src/lib/seq-lib.fw`](src/lib/seq-lib.fw), with
`seqNil`, `seqCons`, `seqAppend`, `seqReverse`, `seqFirst`, `seqLast`, and
`seqIsEmpty`. It sits alongside the existing iso-recursive `List A`; `Seq`
operations use folds and avoid the native backend's current call-by-value
`fix` limitation. `seqReverse` copies tails with append and is quadratic.
Runtime primitives require native execution; `--run` and `--emit-core` reject
modules that use them. For text files, import `file-lib.fw`, which provides
`readFile : String -> IO (Result Error String)` and
`writeFile : String -> String -> IO (Result Error Unit)` using `Err`/`Ok` from
`result-lib.fw`. `Error` is currently a `String`; filesystem failures are
returned as values instead of terminating the process. Relative paths use the
process working directory. Files must be valid UTF-8 and are limited to 1 MiB.
Writes open in truncate mode; a failed write can leave a truncated or partial
file. These are text APIs, not binary-safe file APIs. `args-lib.fw` defines a
Church String-list `Args` type and deferred
`getArgs : IO (Result Error Args)`. It omits argv[0], preserves argument
boundaries, and returns errors for invalid UTF-8, more than 4,096 arguments,
an argument over 65,536 bytes, or more than 1 MiB of argument text.
`process-lib.fw` adds `runProcess : String -> Args -> IO (Result Error Unit)`.
It executes programs directly, searches `PATH` without shell fallback, and
inherits the environment, working directory, and standard streams. Only exit
status zero returns `Ok`; launch failures, nonzero exits, and signals return
`Err`. The executable path is limited to 1 MiB and arguments use the bounds
above. This Linux/POSIX API has no timeout, sandbox, output capture, or
privilege reduction, so object programs have the host process's authority.
Actions are deferred and replay starts a new child. The
`native-cc-driver.fw` example invokes `cc` to build an executable from source
and output paths. Line input and path manipulation remain future work.
`--source-bytes N` bounds bytes read from distinct canonical source files
(default 67,108,864); repeated reads in the same compilation use a source cache.
`--parser-nodes N` defaults to 2,000,000 and charges tokenizer entries plus
located and erased syntax nodes across the root and imported files.
`--parser-depth N` defaults to 2,048 and bounds recursive parser calls, including
wide lists as well as nested lists.
`--module-visits N` bounds module loads, including the root module and repeated
import traversals (default 10,000). These limits report phase, observed work,
configured limit, source path, and a stable error code. They do not bound
all intermediate allocations or total memory. `--lexical-resolution-nodes N`
defaults to 2,000,000 and charges the name-reservation scan plus output-node
rewrites that assign unique internal binder names. Root and imported module
expressions share this counter; errors identify `E_LEXICAL_RESOLUTION_LIMIT`,
the phase, consumed work, limit, and source path.
`--expansion-created-nodes N` defaults to 2,000,000 and charges the complete
surface tree emitted by each syntax-template rewrite, shared across nested and
imported rewrites. It bounds aggregate template-output nodes in addition to
rewrite steps, but does not count every temporary allocation during building.
`--substitution-fuel N` defaults to 1,000,000 and bounds surface-substitution
node visits plus the core nodes copied into each replacement. Module
definitions, syntax templates, and `main` share this counter. JSON success
records include a `resources` object with source bytes, parser nodes and peak
parser depth, lexical-resolution and expansion-created nodes, module visits,
and substitution, generated-core, checker, and normalization/equality work
consumed.
`--generated-nodes N` defaults
to 1,000,000 and caps the checked term plus its normalized result type before
formatting. `--output-bytes N` defaults to 16,777,216 and caps bytes written to
stdout, including the trailing newline. The output-byte check occurs after
formatting, so it limits emitted output but not peak formatting memory.
`--checker-fuel N` and `--normalization-fuel N` default to 50,000,000. Current
typed-metaprogramming tests exceed 10 million checker visits, and recursive
List examples exceed 10 million normalization visits.
They are per-compilation counters shared across module loading and elaboration:
the former counts kind-checker/type-checker rule visits, and the latter counts
type-normalization, type-substitution, and type-equality visits. Their stable
errors are `E_CHECKER_LIMIT` and `E_NORMALIZATION_LIMIT`.

```sh
./bootstrap --json --check --expansion-fuel 1000000 examples/if-true.fw
./bootstrap --weak-head --fuel 100000 --json examples/modules/list-length-one.fw
./bootstrap --emit-core examples/modules/standard-object-syntax.fw > core.fw
./bootstrap --check core.fw
./bootstrap --json --check --source-bytes 4096 --module-visits 32 examples/modules/main.fw
./bootstrap --json --check --lexical-resolution-nodes 200000 examples/modules/main.fw
./bootstrap --json --check --expansion-created-nodes 50000 examples/modules/unless-syntax-demo.fw
./bootstrap --json --check --substitution-fuel 100000 examples/modules/main.fw
./bootstrap --json --check --generated-nodes 100000 --output-bytes 1048576 examples/modules/main.fw
./bootstrap --json --check --checker-fuel 1000000 --normalization-fuel 2000000 examples/modules/main.fw
```

Malformed parenthesis errors report the input line and column. The parser now
also exposes a located-syntax API with spans on every atom and list; the
existing compiler entry point still erases those spans, so grammar-shape,
type, and expansion errors do not yet preserve full provenance.

Build and run the checks with OCaml 5.4.1 and `make test`; this is the exact
compiler version used by CI. The project uses only the OCaml standard library
and `unix.cma`. [`docs/first-project.md`](docs/first-project.md) walks through
the pinned setup and a client module kept outside the repository. CI runs the
same suite, including that external-directory walkthrough, on pull requests
and pushes. The workflow pins the hosted runner to Ubuntu 24.04 because the
newer Ubuntu 26.04 image lacks the `musl-tools` package requested by the OCaml
setup action.

## Next research steps

The current program is an OCaml compiler front end plus an interpreter: it
checks and elaborates source to Fωμi core, then evaluates that core in OCaml.
The first native backend slice is now implemented: `--emit-c PATH` writes C,
and `--exe PATH` invokes `CC` (default `cc`) to produce a machine-code
executable. Checked Church `Bool` programs report true/false through exit
statuses 0/1. The runtime also has a first effectful `IO Unit` entrypoint and
the versioned `stdout.bool/v1`, `stdout.utf8/v1`,
`filesystem.read-utf8/v1` / `filesystem.write-utf8/v1`, and
`args.utf8-list/v1`, and `process.direct/v1` primitives. It supports
Church-encoded UTF-8 text files, bounded command-line arguments, and direct
process execution with structured `Result` errors, but does not yet provide
binary files or path manipulation. The
previous research gates A–H are complete
for their bounded acceptance criteria, including typed self-representation,
library-authored expression extensions, and a query/binding DSL. The limits of
those results remain documented in [plan.md](plan.md) and
[`docs/trusted-boundary.md`](docs/trusted-boundary.md).

The broader native compiler and self-hosting goal, tracked in GitHub
[issue #141](https://github.com/raven6941/fomega-mui/issues/141), is to finish
the runtime libraries and then self-host the compiler. Runtime semantics and
the C11-to-machine-code backend gates are complete. Text-file,
command-line-argument, and direct process APIs are available; the small
object-language C-toolchain wrapper demonstrates the compiler-driver
foundation. See the staged roadmap in
[`docs/native-compiler-roadmap.md`](docs/native-compiler-roadmap.md) and file
API issue [#149](https://github.com/raven6941/fomega-mui/issues/149),
argument issue [#151](https://github.com/raven6941/fomega-mui/issues/151), and
process issue [#152](https://github.com/raven6941/fomega-mui/issues/152).
Self-hosting remains gated on a usable native runtime and basic libraries.

The first semantics experiment is `Runtime_evaluator`: an explicit,
fuel-bounded left-to-right call-by-value reference evaluator. It is tested
separately and is not wired into the CLI or used as a native backend; the
existing full and weak-head modes keep their current behavior.

`make test` also runs an independent nameless binding oracle; it cross-checks
root term beta, type beta under an open term body, and unfold-of-fold reductions
against the weak-head evaluator, including result-type preservation.

The generated-execution design spike selects typed object-language consumers
over host reification of `Exp`; see
[docs/generated-execution-design.md](docs/generated-execution-design.md).
The CLI executes supported generated Boolean results through the
object-language evaluator. Reference-backed expansions still rely on host
lowering, while generated-only non-Boolean results are reported as encoded
weak-head `Exp` observations. See the explicit limits in
[`docs/generated-execution-design.md`](docs/generated-execution-design.md).
`--expansion-fuel` bounds handler computation; `--fuel` bounds execution of the
generated result and reports a distinct structured exhaustion error.
The generated-only Pair and recursive List demos consume their `Exp` values
with ordinary typed object-language handlers and decode only the final Bool.
[`generated-pair-observation.fw`](examples/modules/generated-pair-observation.fw)
also demonstrates the CLI's non-Boolean contract: it reports the checked
`typed-exp` artifact and its encoded weak-head Exp observation without a
Pair-specific host decoder. The source-authored `fixExp` helper also builds a
diverging represented fixpoint; CI checks that runtime `--fuel` reports
`E_GENERATED_RUNTIME_FUEL` after handler computation has finished.
[`generated-pair-open-context.fw`](examples/modules/generated-pair-open-context.fw)
also checks a non-Boolean generated result when its source operand is in a
term-binder context, then verifies the closed CLI result remains a typed-Exp
observation.
[`generated-wrong-result-index.fw`](examples/modules/generated-wrong-result-index.fw)
checks that a handler whose Exp result index disagrees with its declaration is
rejected before generated evaluation.
[`generated-pair-application-open.fw`](examples/modules/generated-pair-application-open.fw)
uses `typedApplyExp` to construct an application of a bound function beneath a
binder and observes the resulting Pair without decoding it in the host.

See [plan.md](plan.md) for the full research question, architecture options,
implementation milestones, demos, regression tests, and decision gates.
See [docs/research-notes.md](docs/research-notes.md) for the first artifact
inspection and runnable representation-operation experiments. Try
`./bootstrap --quote-roundtrip examples/roundtrip-binders.fw` to see the
nameless binder round trip.
`make test` also checks and evaluates a type-indexed object-language `Exp A`
representation and `isAbs` over term and type abstractions/applications; see
the implementation in [src/core/typed_exp.ml](src/core/typed_exp.ml) and its test driver in
[tests/typed_exp_is_abs.ml](tests/typed_exp_is_abs.ml). It covers all seven
`PExpF` cases, including fold and unfold, and checks a host-side quotation
bridge that emits `Exp A` for closed core terms. It also checks a
Church-encoded `LetSyntax A B` constructor and expander, a typed conditional
syntax node/expander, Church pairs, and iso-recursive `Maybe` constructors and
elimination, and a recursive `List` with `nil`, `cons`, and one-layer
elimination. An imported `List.length` uses `foldList` and bounded weak-head
evaluation to compute parity. `List.map` is defined through `foldList` in a
separate module and tested over both elements. The `let` bridge covers four
restricted source shapes. Conditional examples and the module-authored
`unless` handler package typed operands and invoke object-language expanders.
The legacy `unless` protocol is restricted to closed Boolean arguments and
checked against a host reference expansion. The v1 protocol also supports
typed caller-context operands and one scoped binding form. CI checks standard
`let`/`if`/`when` and user-defined handlers through the same protocol with the
legacy adapters disabled, and composes imported binding/nonbinding handlers
under term and type binders. A bounded context generator also places extension
calls in module definitions and mains beneath nested term/type binders and
applications, with independently specified Boolean observations. A test-only
`prefer-no` extension composes with the existing `choose` handler in an unseen
module context without compiler changes; see
`tests/generated_extension_contexts.ml`.
The checker also exposes `Calculus.check` for introduction forms against an
expected type; CI covers lambda, type-abstraction, and fold checking plus
forged elaboration rejection in `tests/elaboration_test.ml`.
