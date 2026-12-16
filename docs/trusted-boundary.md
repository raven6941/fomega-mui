# Trusted and compiler-owned boundaries

This audit describes the current implementation, not a formal proof of its
soundness. The host OCaml executable remains the trusted computing base. The
project's claim is narrower: generated declarations and terms are checked by
the same kind and term checker before they are accepted.

## Trusted implementation

| Component | Current responsibility | Evidence |
| --- | --- | --- |
| Core AST and parser | Represent kinds, types, and terms; parse the core and a few derived forms | [`src/core/syntax.ml`](../src/core/syntax.ml), [`src/core/parser.ml`](../src/core/parser.ml) |
| Kind and term checker | Check kinds, infer terms, and check introductions against expected types | [`src/core/calculus.ml`](../src/core/calculus.ml), especially `kind_of`, `type_of`, and `check` |
| Module loader | Canonicalize existing import paths, provide `builtin:typed-exp` and the checked `builtin:typed-exp/v1` representation API, expand bounded syntax templates (including fresh-name markers), parse v1 typed expression and one-binding descriptors, resolve binding operands to fresh lexical identities, lower `data`, and check declarations | [`src/core/module_system.ml`](../src/core/module_system.ml), [`src/core/parser.ml`](../src/core/parser.ml), [`module-syntax-templates.md`](module-syntax-templates.md), [`object-language-syntax-modules.md`](object-language-syntax-modules.md) |
| Surface elaborator | Traverse core forms, derived `fix`, and `let`/`if`/`when` with explicit kind/term/representation contexts and expected types; resolve module aliases and create typed `Exp` representations | [`src/core/surface_expansion.ml`](../src/core/surface_expansion.ml), [`src/core/main.ml`](../src/core/main.ml), [`surface-extension-registry.md`](surface-extension-registry.md) |
| Contextual object-syntax bridge | Dispatch module-authored handlers through the shared registry; elaborate declared expressions and binding bodies in the caller's active kind/term context; substitute descriptor types before inserting caller operands; pass bindings as typed `Exp (A -> B)` values; compare generated quotations with type indices modulo type β-equivalence | [`src/core/surface_expansion.ml`](../src/core/surface_expansion.ml), [`src/core/typed_exp.ml`](../src/core/typed_exp.ml), [`typed-syntax-protocol.md`](typed-syntax-protocol.md) |
| Evaluators | `--run` uses full or weak-head evaluation, optionally with fuel; the explicit left-to-right call-by-value reference runtime is separately tested. `--exe` uses the native C call-by-value runtime | [`src/core/calculus.ml`](../src/core/calculus.ml), [`src/core/runtime_evaluator.ml`](../src/core/runtime_evaluator.ml), [`src/core/native_c.ml`](../src/core/native_c.ml) |
| Native runtime ABI | `builtin:runtime/v1` registers typed console globals; `builtin:filesystem/v1` validates Church `Result`/`Error` and exposes canonical path resolution plus exact path-byte equality; `builtin:args/v1` validates Church `Args`; `builtin:process/v1` checks the same type encodings before registering `runProcess`; `builtin:bytes/v1` registers a generic UTF-8 byte fold and bounded byte equality; `builtin:index/v1` validates Church `Index`/`Bool` encodings and supplies bounded native counters; `builtin:text/v1` validates the `String`/`Index` encodings and exposes bounded UTF-8 slicing. Symbols map to versioned runtime functions or deferred IO actions. String literals and arguments use UTF-8 pointer-plus-length storage; filesystem, argument, and process failures return Church `Err` values | [`src/core/module_system.ml`](../src/core/module_system.ml), [`src/core/native_c.ml`](../src/core/native_c.ml), [`src/core/parser.ml`](../src/core/parser.ml), [`src/lib/string-lib.fw`](../src/lib/string-lib.fw), [`src/lib/bytes-lib.fw`](../src/lib/bytes-lib.fw), [`src/lib/index-lib.fw`](../src/lib/index-lib.fw), [`src/lib/text-lib.fw`](../src/lib/text-lib.fw), [`src/lib/result-lib.fw`](../src/lib/result-lib.fw), [`src/lib/file-lib.fw`](../src/lib/file-lib.fw), [`src/lib/args-lib.fw`](../src/lib/args-lib.fw), [`src/lib/process-lib.fw`](../src/lib/process-lib.fw) |
| Native code generation | OCaml lowers checked core to C11; `CC` (default `cc`) compiles and links it. Closure, Result, and Args list representations, filesystem/console/process operations, process entry and argv capture, allocation, and fuel/stack checks are trusted | [`src/core/native_c.ml`](../src/core/native_c.ml), [`src/core/main.ml`](../src/core/main.ml) |

The checker now documents its named-AST binding invariants in
[`binding-invariants.md`](binding-invariants.md). The P0 regressions exercise
alpha-equivalence under nested shadowing, type abstraction across an open term
context, cross-sort capture-avoiding substitution, and public context
validation. These checks strengthen the seed but are not a formal proof of
type safety; resolved source identities and macro scope remain open work.

`Parser.parse_located` provides a parallel surface tree with a span for each
atom and list. The CLI and module loader use a compilation-local origin map
through resolution, lowering, imports, expansion, and typechecking; the
compatibility `Parser.parse` API still erases locations. The origin map is
per-node diagnostic metadata, not first-class lexical identity or a proof of
semantic preservation. See [`scoping-and-origins.md`](scoping-and-origins.md)
and [`source-origins.md`](source-origins.md).

Module syntax definitions snapshot the term values and type aliases visible at
their definition site. Expansion resolves those helpers before inserting
matched caller operands, and nested expansion-shape errors report the macro
name chain. These safeguards still operate on string identifiers; generated
syntax does not carry spans or an origin chain into the typechecker.

The surface extension registry now belongs to a fresh compilation session;
custom registrations and module syntax handlers cannot leak into later CLI
compilations. Syntax templates also resolve definition-site helpers before
operand insertion, freshen introduced term/type binders, and support an
explicit `(bind $name)` caller-binding descriptor. These remain OCaml-owned
string-name rewrites rather than first-class scope identities. Per-node source
origins and precise nested-node traces in typechecking errors remain open under
issue #64. Module-main type errors now retain the root call location and the
macro names/definition locations recorded during successful syntax expansion;
this is a root-level trace, not a source map for each generated node.

The v1 typed representation API is generated from `Typed_exp` definitions in
the host and then kind/type checked when imported. This means the published
terms cannot bypass the checker, while their source authoring and generation
remain part of the bootstrap trust boundary. See the API seed and migration
limits in [`object-language-syntax-modules.md`](object-language-syntax-modules.md).

The native runtime's `builtin:runtime/v1` import is another explicit trusted
boundary. The module loader supplies the primitive's signature to the normal
typechecker; code generation recognizes only its versioned symbol identifier.
The C implementation must obey that signature and the documented deferred
`IO` action semantics. The checked signature alone cannot prove the foreign
implementation correct. Runtime globals require native execution, and
`--emit-core` rejects them because a standalone core term would otherwise have
an unbound variable. An `IO Unit` entrypoint is instantiated at result type
`Unit`, receives the identity continuation `Unit -> Unit`, discards the
returned Unit, and exits zero after successful completion; it must not decode
that result using the Church `Bool` representation.

UTF-8 string literals are also compiler-owned constants. The reader decodes a
small explicit escape set and rejects malformed or invalid UTF-8 literals; the
module loader checks their type against `String`, the library Church list of
Church naturals, and registers a synthetic runtime global for each constant.
C generation stores a pointer-plus-length value, preserves embedded NUL, and
implements type application and list folding so literals behave like ordinary
Church lists. `writeString` also traverses ordinary list values and validates
their UTF-8 bytes. The C runtime uses process-lifetime allocation; literals
cannot be interpreted by `--run` or serialized as standalone core.

`builtin:filesystem/v1` requires `Error` to alias `String` and `Result` to use
the exact Church sum shape provided by `result-lib.fw`. The C runtime
represents file results with a tagged value whose eliminator invokes the same
error or success continuation a Church `Err`/`Ok` value would call. `readFile`,
`writeFile`, and `canonicalizePath` execute only when their CPS IO actions are
run. They use host filesystem paths relative to the process working directory,
limit UTF-8 text files to 1 MiB, and return filesystem failures as `Result`
strings. `canonicalizePath` resolves an existing path to its absolute form,
following symlinks. `pathEqualNative` compares path-string values byte by byte
and charges fuel for each compared byte; callers canonicalize first when they
need filesystem path identity. The object-language `path-lib.fw` performs
relative path joining and parent-directory extraction, and composes those
operations with `canonicalizePath` in `canonicalizeImportPath`. Writes
truncate the destination and can leave partial output on failure. There is no
path sandbox, binary file API, or atomic-write guarantee in this slice.

`builtin:args/v1` requires the UTF-8 `String`, `Error = String`, Church
`Result`, and Church `Args` encodings before it registers
`getArgs : IO (Result Error Args)`. The native entrypoint passes `argc` and
`argv`; the runtime omits argv[0], validates each argument as UTF-8, and caps
the vector at 4,096 arguments, 65,536 bytes per argument, and 1 MiB total.
Invalid values produce a Church `Err`. The C runtime stores the arguments as
tagged list nodes whose type eliminator folds from right to left as the
specified Church list does. The process argument vector is an OS input and
cannot contain embedded NUL bytes.

`builtin:process/v1` requires the runtime and checked Args, String, Error, and
Result encodings. It registers
`runProcess : String -> Args -> IO (Result Error Unit)` as the versioned
`process.direct/v1` primitive. On native execution it validates the executable
path and every argument, builds a null-terminated argv vector, and uses direct
`execve` attempts, searching PATH itself when the name has no slash. It never
falls back to a shell. The child inherits the parent's environment, current
directory, and standard streams. Exit zero maps to `Ok`; nonzero exit, signal
termination, and launch/wait failures map to `Err` strings. It shares the
4,096 argument, 65,536-byte per argument, and 1 MiB aggregate limits, and
limits the executable path to 1 MiB. Actions are deferred; running an action
again launches another child. This initial ABI targets Linux/POSIX and has no
timeout, output capture, sandbox, process-tree control, or privilege
reduction. Programs invoking it inherit the host process's authority.

The current core has two kind constructors, nine type AST constructors, and
seven term AST constructors. This is a syntax inventory, not a measure of
language minimality: parser conveniences, host dispatch, module forms, library
APIs, and evaluator behavior also affect the effective language.

## Extension permissions today

The context-aware elaborator has compiler-owned convenience adapters for
ordinary `let`, `if`, and `when` syntax and accepts registered object-language
handlers before those forms. `standard-object-syntax.fw` declares explicit
typed variants through `syntax-object/v1`; CI disables the old adapters while
evaluating a nested use through the object-language Boolean evaluator.
Registered host surface rewrites also run recursively
in lexical contexts. CI registers one `choose` rewrite and exercises it beneath
application, lambda/type-lambda, type application, fold/unfold, and `fix`, as
well as in a non-special-shaped `let` body. Modules can declare and
import bounded first-order syntax templates; generated `lam`, `let`, and `tlam`
binders are freshened by the host expander, while `(fresh hint)` remains a
compatibility marker and `(bind $name)` explicitly binds a caller identifier.
Matching, scope rewriting, and substitution are still host code.
Modules can also bind a checked Fω handler to a legacy two-Boolean
`syntax-object`, or use `syntax-object/v1` for declared expression/type
operands and one scoped binding operand. The v1 bridge elaborates operands in
the active caller context and checks the handler's indexed result against a
reference expansion. This provides a common registration/checking route for
the experimental standard forms, but does not establish complete
user/standard-library diagnostic or composition parity. CI compares the same
caller-context operand type error for standard and user handlers after
removing source locations. Modules own imports, aliases,
definitions, `main`, and two
host-lowered `data` encodings: non-recursive Church sums and one restricted
recursive, one-parameter `μ` data form. See
[`library-data-syntax.md`](library-data-syntax.md).

These extensions cannot supply an unchecked `(term, type)` pair. The surface
bridge validates the object expansion's `Exp A` index and compares the
represented result with the selected host lowering; the CLI checks the core
program's inferred type. The module loader kind-checks generated aliases and
checks generated term definitions before adding them to scope. CI has positive
and negative cases for both paths. These checks show that current host-owned
features do not bypass the checker. They do not prove checker soundness,
extension isolation, or full user/standard-library parity.

## What remains privileged

1. The reader decides which core and surface forms can be written.
2. The host bridge parses source shape and descriptors, resolves binding
   identity, constructs typed macro arguments, and chooses which
   object-language expander to run; the legacy adapter is fixed to two closed
   `Bool` operands. V1 normally uses a reference template, but explicitly
   supports `(generated-only)` for an authoritative typed-Exp artifact.
3. The host module loader owns declaration expansion, import resolution,
   declaration ordering, and type/term environments.
4. Generated-only execution has a checked observer for canonical Boolean
   results. Other result types remain encoded weak-head `Exp` observations;
   no host runtime decoder or general reifier exists, and the ordinary
   reference-backed path continues to execute its host lowering.
5. The OCaml checker, substitution, and evaluator are trusted implementation
   code, and no machine-checked proof establishes their correspondence to the
   paper.

The next extensibility test should move a capability from this host list into
ordinary library code while keeping the kind and term checker as the gate for
all produced core. A successful test should compare both user and standard
library extension paths and reject a deliberately forged result.
