# Native compiler, runtime, libraries, and self-hosting roadmap

The next project direction, tracked in GitHub
[issue #141](https://github.com/raven6941/fomega-mui/issues/141), is to turn the
checked Fωμi program into a native executable, then move the compiler
implementation itself into Fωμi. Self-hosting comes after a usable runtime and
the libraries the compiler needs. This document separates the initial
recommendations from questions that must be settled before implementation.

## Goal and trust model

The compiler pipeline should be:

```text
source modules
  → macro expansion and elaboration
  → trusted kind/type checking
  → typed Fωμi core
  → runtime lowering and closure conversion
  → native executable + small runtime
```

The first native compiler remains OCaml code. Its job is to emit and link a
native executable, rather than interpret the source term. Self-hosting later
means reimplementing the source compiler in Fωμi and compiling that compiler
with the OCaml bootstrap. It does not, by itself, remove the checker, runtime,
C compiler, or bootstrap artifact from the trusted computing base.

Keep three roles explicit:

- **Compile-time evaluator:** executes object-language expansion and
  metaprograms under compile-time fuel.
- **Reference runtime:** an OCaml implementation of the chosen executable
  semantics, used for differential tests and interpreted development runs.
- **Native runtime:** C support for closures, allocation, primitive values,
  IO, and process entry. Generated machine code calls this runtime through a
  versioned ABI.

The existing full evaluator normalizes beneath lambdas; the weak-head evaluator
uses leftmost-outermost reduction. Neither is an adequate implicit definition
of effectful runtime order. Before native execution is implemented, specify an
explicit runtime semantics and test the reference evaluator against it. The
recommended initial runtime is left-to-right call-by-value, which gives file
and IO operations predictable order. Preserve existing normalization and
weak-head commands for their current purposes; do not silently change their
meaning.

## First backend recommendation: C source to a native executable

Start with a portable C11 backend and the platform C compiler (`CC`, default
`cc`) as the machine-code assembler/linker. Initially target the host platform
only, with Ubuntu 24.04 in CI; cross-compilation and target selection come
later. The Fωμi compiler should support
`--emit-c` for inspection and `--exe` for the complete compile/link path. This
produces a native machine-code executable while avoiding an early dependency on
OCaml LLVM bindings or one processor's assembly syntax. Be precise in docs:
the Fωμi backend emits C, and the configured C toolchain emits machine code.

Keep the backend boundary small and versioned. Initial lowering rules:

- Type abstractions and type applications erase after checking.
- `fold` and `unfold` erase after checking; iso-recursion has no runtime tag.
- `Typecase` is reduced during type checking/elaboration and has no runtime
  type reflection.
- Term lambdas become C functions plus environments; applications call through
  a uniform closure ABI.
- Derived `fix` is lowered to its checked core form before code generation.
  Its fold/unfold expansion eta-delays recursive self-calls under leading
  `forall` and function arrows so terminating function-valued recursion works
  with native call-by-value. A non-function-valued `fix` can still diverge
  immediately; recursive algorithms should expose a function boundary.

For the first working slice, use a uniform tagged `Value` ABI for closures and
runtime primitives. Emit deterministic C and run it through the same C compiler
in CI. Optimize or monomorphize only after tests establish that the simple ABI
works for all seven core term forms, open lexical contexts, polymorphism,
higher-kinded types, and recursive types. The backend must reject unsupported
forms explicitly, never emit an unrelated fallback program.

A C backend is a staged implementation choice, not a claim that C is the final
language or that C compilation alone proves semantic preservation. Keep emitted
C as a reviewable debugging artifact. Reconsider direct LLVM IR only if C ABI,
performance, or diagnostics become a demonstrated blocker.

## Runtime entrypoint and primitive boundary

A native module needs one checked entrypoint. The recommended eventual contract
is `main : IO (Result Unit Error)` (or a similarly explicit result type), with
`IO` and `Result` initially supplied as libraries. The executable runner owns
process startup and exit status. A program that fails reports an error to
stderr and returns nonzero; it must not encode effects as arbitrary evaluation
of a pure term.

The core calculus should not gain file or console operations. Instead, provide
a narrow `builtin:runtime/v1` interface with explicitly typed foreign
operations. The type checker validates declarations and calls; the native
linker resolves only the supported runtime symbol table. Keep primitive
operations small and versioned. Library code composes them into ordinary
functions and data encodings.

The C runtime needs a documented policy for allocation and stack use before the
self-hosted compiler milestone. General recursion and cyclic closure graphs make
naive reference counting unsafe. The first prototype may use process-lifetime
allocation with explicit limits, but self-hosting acceptance requires either a
collector or a demonstrated bounded-memory execution strategy; do not leave
unbounded allocation as an undocumented default.

## Basic library layers

Build and test these as checked modules with runnable clients. Keep the C ABI
surface separate from library definitions.

### Pure base

- `Unit`, `Bool`, `Pair`, `Either`, `Option`, `Result`, and `List`.
- `Int64`, `Char`, `String`, and byte buffers, with a small set of runtime
  primitives for values that cannot be represented efficiently as Church
  encodings.
- Equality/comparison, string construction and concatenation, parsing and
  formatting, and list/byte iteration.

Use typed wrappers around runtime values and precise errors. Do not add parser
literals or kernel constructors until a library/FFI interface cannot express
the required behavior cleanly.

### IO and files

Use `IO A` as an explicit action whose effects occur only when the entrypoint
runner executes it. `return` and `bind` should be library operations; runtime
functions create actions but do not perform an effect merely because a value is
constructed. This avoids order depending on compile-time expansion or on
normalizing arbitrary terms. The runtime contract must state whether an action
value can be run more than once and what repeated execution means.

Provide, in stages:

1. `stdout`, `stderr`, `readLine`, command-line arguments, and exit status.
2. Opaque file handles with open/read/write/close and `Result` errors.
3. Paths, current directory, existence/stat, directory listing, and safe path
   joining/normalization.
4. Process execution with explicit arguments, working directory, exit status,
   and captured or inherited streams. The native compiler needs this to invoke
   `CC` during `--exe` linking when that is not done by an outer driver.

The file API must specify text versus bytes, newline treatment, encoding,
ownership, close-on-error behavior, and whether writes are buffered. Avoid a
single untyped `system` or arbitrary shell escape as the compiler's IO API.

## Implementation gates

### N. Runtime semantics and backend contract

Write the runtime evaluation rules, entrypoint type, closure/value ABI, C
compiler invocation, error behavior, allocation policy, and supported subset.
Add a small independent runtime evaluator to OCaml and tests for evaluation
order, unused divergent arguments, recursive calls, and failures. Compare the
native and reference executions on a terminating generated corpus.

**Progress:** `src/core/runtime_evaluator.ml` now implements a fuel-bounded
left-to-right call-by-value reference evaluator for the seven core term forms.
Its tests show that an unused divergent argument diverges under this runtime,
while the existing weak-head evaluator returns the result; they also cover
type beta, fold/unfold, lambda laziness, and fuel exhaustion. This is an
experimental semantics oracle only; the CLI and native backend do not use it
yet, and the existing evaluator defaults are unchanged.

**Exit:** all seven term constructors have an explicit lowering rule or an
explicitly rejected boundary; evaluation order and effect sequencing are
specified; an emitted C artifact is deterministic and reproducible.

### O. Native executable slice

Implement `--emit-c` and `--exe` for the declared subset. Start with curried
functions, closures/environments, applications, erased type forms, and
recursive values. Add a small C test harness that invokes generated functions
and checks observations; then make normal builds produce executables.

**Progress:** the first vertical slice is available through `--emit-c PATH` and
`--exe PATH`. It accepts a closed, checked Church `Bool` result, lowers all
seven term constructors to C with left-to-right call-by-value order, and uses
`CC` (one executable name, default `cc`) to build the executable. The executable
observes Church true as exit status 0 and Church false as status 1. It also
accepts `IO Unit`, instantiates it at `R = Unit`, and runs it once with the Unit
identity continuation. The returned Unit is discarded and successful actions
exit zero. It uses process-lifetime allocation, a 1,024-call stack limit, and
the configured term fuel limit. Open terms and generated-only `typed-exp`
artifacts are rejected in this stage.

**Exit:** CI compiles and runs positive programs with the host C toolchain,
rejects ill-typed input before code generation, exercises bounded recursion,
and checks results against the reference runtime. Tests inspect that the
reported/generated artifact is the one actually executed.

### P. Runtime primitives and libraries

Add `builtin:runtime/v1`, core scalar/byte primitives, the pure base libraries,
then IO, files, paths, and process APIs. Build visible examples such as a line
echo program, a file-copy program, and a compiler-driver program that reads a
source file and writes generated C/executable output. Include error paths and
resource limits for file sizes and process output.

**Progress:** `src/lib/io-lib.fw` defines `Unit`, `Bool`, `IO A` as the Church
continuation type `forall R. (Unit -> R) -> R`, and ordinary `return`, `bind`,
and identity-continuation `run` functions. `builtin:runtime/v1` provides
deferred `writeBool` and `writeString` actions. `string-lib.fw` defines `Byte`
as a Church natural and `String` as a Church list of bytes; native literals
implement that list eliminator, validate UTF-8, preserve embedded NUL, and
have a 1 MiB limit. `console-lib.fw` composes `writeLine` from library IO and
`writeString`.

Issue #149's file API slice added `result-lib.fw` and the separately versioned
`builtin:filesystem/v1`. `file-lib.fw` provides deferred
`readFile : String -> IO (Result Error String)` and
`writeFile : String -> String -> IO (Result Error Unit)`. `Error` is a
`String`; filesystem failures are returned as `Err` results. These are
bounded UTF-8 text operations with relative paths resolved from the process
working directory. Writes truncate and may leave partial data on failure. CI
checks read replay, file copying, read/write errors, invalid UTF-8, and the
1 MiB limit. Path handling was added in later filesystem-library work; line
input and binary files remain future library work.

Issue #155 adds pure byte and string helpers plus a call-by-value-safe Church
sequence API. The sequence is separate from iso-recursive `List`: the current
`List` fold uses derived `fix`, and native traversals exhaust the bounded stack
even on short examples. This recursion limitation is tracked in #156. The
string prefix/equality implementations also revisit suffixes and are currently
only practical for small inputs; the self-hosted lexer needs a single-pass
strategy or a more efficient object-language representation before it can
process ordinary source files comfortably. Issue #159 adds
`src/lib/bytes-lib.fw`, exposing the generic typed `foldBytesLeft` operation
from `builtin:bytes/v1`; it scans valid UTF-8 strings in source order with
bounded per-byte stack depth and also provides native byte equality. This is a
reusable text-iteration capability, not a parser primitive. Issue #160 uses it
as the starting point for an object-language source reader. The reader also
depends on issue #163's reusable `Index` scalar: a bounded Church-natural API
with zero, successor, equality, and limit values, backed by compact native
values so per-byte line and column updates do not expand Church arithmetic.
Values are limited to 1,048,577; successor at the limit fails. The ABI
validates the declared `Index` and `Bool` encodings; parser behavior and
position state remain ordinary object-language code. A one-megabyte scan uses
an explicit 10,000,000-step runtime fuel budget rather than the lower default.
Issue #165 adds the generic `sliceString : String -> Index -> Index -> String`
operation from `builtin:text/v1`. It uses half-open byte spans, validates
UTF-8 boundaries, supports native and Church-constructed strings, and charges
fuel in proportion to source bytes scanned and result bytes copied. It
contains no lexer or parser logic; the Fωμi reader uses it to extract token
spans. Native examples and CI cover multibyte boundaries, invalid ranges,
wrong import order, native-only behavior, and a one-megabyte slice.

Issue #151 adds `args-lib.fw` and `builtin:args/v1`. Its deferred
`getArgs : IO (Result Error Args)` action excludes argv[0] and returns a
library-defined Church list of UTF-8 strings. The runtime rejects invalid
UTF-8, more than 4,096 arguments, a single argument over 65,536 bytes, or more
than 1 MiB of argument text with a typed `Err`. A library-authored file-copy
CLI demonstrates ordinary argument and file API composition.

Issue #152 adds `process-lib.fw` and `builtin:process/v1`, with
`runProcess : String -> Args -> IO (Result Error Unit)`. It uses direct
`execve` calls with explicit argv and PATH lookup, never shell fallback. The
child inherits environment, standard streams, and working directory. Exit
zero returns `Ok`; nonzero status, signal termination, and launch or wait
errors return `Err`. It uses the argument API's bounds and limits executable
paths to 1 MiB. Process actions are deferred and replay starts a fresh child.
There is no timeout, sandbox, process-tree control, privilege reduction, or
output capture. The issue's `native-cc-driver.fw` example exercises the
object-language argument, process, and result libraries to run `cc` on a C
source file and produce a runnable executable. This is a toolchain invocation
demo, not yet the Fωμi compiler driver. Issue #188 establishes path handling
as a requirement for recursive object-language module loading. The generic
filesystem ABI provides `canonicalizePath` and `pathEqualNative`; path joining
and module-graph logic remain object-language work. Line input and binary
files remain future library work, and self-hosting remains a later gate.

**Exit:** a clean checkout builds and runs the examples without OCaml-specific
library access from object-language code; runtime symbols and types are
versioned and documented.

### Q. Self-host the compiler

Only start after O and P. Implement the compiler frontend and C backend in the
object language, using the new file, byte/string, process, and error libraries.
Bootstrap with the OCaml compiler (stage 0), build a native Fωμi compiler
(stage 1), and use stage 1 to compile the compiler source again (stage 2).
Compare stage 1 and stage 2 behavior and generated artifacts on a pinned test
corpus. Keep the reference checker/runtime and native runtime tests in CI.

**Exit:** stage 1 compiles user programs to native executables, stage 1 can
compile its own source to stage 2, stage 2 passes the same compiler tests, and
the remaining OCaml/C trusted boundary is documented. This is a bootstrapping
result, not a formal proof that the compiler is correct.

## Decisions to record before implementation

The recommendations above are starting points. Each gate must record the
actual choices and evidence for:

- strict call-by-value runtime versus preserving the current weak-head
  observational behavior;
- C11 backend and host-toolchain portability versus direct LLVM/assembly;
- uniform tagged values versus type-specialized C representation;
- allocation/GC and C-stack strategy for recursive and long-running programs;
- `IO` action replay, error model, and entrypoint result type;
- the exact primitive whitelist, ABI versioning, and untrusted foreign-code
  boundary;
- reproducible builds, debug/source mapping, and executable artifact identity.

Do not couple these decisions to self-hosting prematurely. First produce a
useful native compiler with ordinary library clients; then use those libraries
to make the compiler self-hostable.
