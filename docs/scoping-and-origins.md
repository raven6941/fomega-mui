# Source spans, binding identity, and macro origins

This document records the scoping contract being implemented for issue #64.
`Parser.parse_located` retains a source span on every atom and list. During
surface compilation, a compilation-local origin map follows parsed nodes
through lexical resolution, core lowering, module loading, and macro
instantiation. Typechecking can therefore report the originating node and its
macro expansion chain. The coverage and limits of this increment are recorded
in [`source-origins.md`](source-origins.md). `Parser.parse` remains a
compatibility API that erases spans.

## Identifier identity

Surface identifiers keep their written spelling for display. Resolution
assigns identities in separate term, type, and syntax namespaces. A binding's
identity is its module identity, namespace, and a fresh compilation-session
counter. Each occurrence resolves to the nearest lexical binding in the
appropriate namespace; a same-spelled binding in another namespace cannot
shadow it. The core can continue using string names during the bootstrap by
encoding resolved identities as fresh internal names before constructing a
`Syntax.term`.

The initial term binders are `lam` and `let`; type binders are `tlam`, `forall`,
and type-level `tlam`. A shared resolver now runs on expanded surface terms
before lowering. It alpha-renames each lexical binder to a unique internal
string and resolves its occurrences in a separate term or type namespace;
globals retain their module names. Tests cover nested shadowing, cross-namespace
same-spelling, and the fact that a `let` binder does not scope over its RHS.
This is the planned host-side encoding of identity, not yet a first-class
identity field retained on every syntax node. Term definitions and type aliases
resolve through their module's import/declaration environment. Existing module
paths pass through `Unix.realpath` before cycle detection, source identity, and
diamond-import deduplication.

## Template scope and intentional binding

Literal identifiers in a syntax template resolve in the defining module.
Matched operands retain their call-site identities when inserted. A
`(fresh hint)` occurrence creates a distinct generated identity for each
expansion. Syntax rules that intentionally bind a caller operand will use an
explicit binding descriptor; ordinary insertion never changes an operand's
identity. The existing explicit `(fresh ...)` template marker remains a
compatibility form while this model is introduced.

The current template implementation snapshots visible term/type declarations
at syntax-definition time and resolves those references before inserting
call-site operands. It also freshens introduced `lam`, `let`, and `tlam`
binders before inserting operands. `(bind $name)` explicitly uses a matched
caller identifier as a binder; ordinary `$name` substitution keeps its
call-site binding. These operations prevent the tested helper and binder
capture cases. The implementation still encodes scope identity as fresh
string names rather than a first-class identity on every identifier node.

## Origins and errors

Located syntax will carry an origin record containing its source span and an
expansion trace. A generated node records both the call-site span and the
template definition span, plus the parent expansion origin. A parse error
points to the token span; an elaboration/type error points to the original
call site and includes the expansion chain. Generated internal identifiers
are for resolution only; diagnostics use the retained surface spelling.

The loader and CLI format the most specific available node origin, followed by
the macro expansion chain. Template-introduced nodes point to template source;
inserted caller operands retain caller source; nested macro calls accumulate
frames across definitions and use sites. Some generated wrapper nodes have no
direct source span and use a descendant or enclosing origin as a fallback.
See [`source-origins.md`](source-origins.md) for executable evidence and
limitations.

## Compilation sessions

Resolution, module exports, syntax registrations, fresh-name counters,
expansion fuel, and origin data belong to one explicit compilation session.
No session mutates a process-global extension registry. Imported declarations
are keyed by canonical module identity, which also makes diamond imports and
cycle detection agree on the same file. `examples/modules/diamond-root.fw`
checks transitive diamond deduplication; `imported-name-shadowing.fw` checks a
local term binder shadowing an imported prelude identifier, and
`canonical-import-main.fw` covers equivalent direct import paths.

Origin maps are compilation-session-local, like expansion and fresh-name state.
This provenance work does not change the string-based internal identity scheme
described above. The remaining issue #64 criteria are tracked in GitHub;
completing this slice alone does not close that issue.
