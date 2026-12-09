# Source spans, binding identity, and macro origins

This document records the scoping contract being implemented for issue #64.
`Parser.parse_located` retains a source span on every atom and list. The CLI
now uses it to report the source location for compilation failures, and module
loading retains the main expression's path and span through typechecking and
surface compilation. `Parser.parse` remains a compatibility API that erases
spans. Nested generated nodes still lose their own spans before elaboration.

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

The current loader reports macro names in nested expansion-shape errors and
the CLI reports a source location for a failing root expression or module
main. Module syntax-template failures now include the source span of the main
call alongside the nested macro-name trace and the source locations of each
participating syntax definition, plus the template use site for nested
generated macro calls. The span attached to a module main is currently the
whole expression; generated syntax nodes do not yet preserve per-node origins
through typechecking. When a successful macro expansion later fails module
typechecking, the root call and participating definition/use-site trace are
retained on the module main diagnostic. This remains root-level trace metadata,
not complete provenance propagation for nested generated nodes or arbitrary
source operands.

## Compilation sessions

Resolution, module exports, syntax registrations, fresh-name counters,
expansion fuel, and origin data belong to one explicit compilation session.
No session mutates a process-global extension registry. Imported declarations
are keyed by canonical module identity, which also makes diamond imports and
cycle detection agree on the same file.

The current parser-location API and this contract are groundwork, not the
issue's exit criteria: expansion output does not yet carry these identities or
origin chains end-to-end.
