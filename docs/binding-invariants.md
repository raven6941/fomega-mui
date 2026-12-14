# Binding invariants in the bootstrap checker

The core AST stores term and type identifiers as strings. The checker and
substitution routines therefore have to preserve lexical binding explicitly;
string equality by itself is not a binding identity.

## Type equivalence

`Calculus.type_equal` normalizes both types and compares binders with paired
binding stacks. At a type variable, it compares the nearest binder depth on
each side. A variable bound on only one side is unequal; variables free on
both sides are equal only when their spellings agree. The kind on each pair of
universal/type-level binders must also agree. This handles nested shadowing
without treating two occurrences of a reused name as the same binder.

## Substitution and checking

Type substitution freshens `forall` and type-level lambda binders when the
replacement has a free variable with the binder's spelling. Term substitution
freshens term binders against free term variables in the replacement and
freshens type binders under `TyLam` against free type variables in the
replacement. Term and type identifiers are different namespaces: a matching
spelling in the other namespace never blocks substitution.

When inference crosses a type abstraction, it freshens that binder if its
spelling occurs free in a term-context type. Otherwise a term variable's
annotation could be reinterpreted as referring to the new binder. Bidirectional
checking aligns a type abstraction with its expected universal type using a
fresh spelling that avoids context and expected-type free variables. Public
`type_of` and `check` entry points reject non-proper term-context and expected
types before using them.

The regression suite includes the three P0 reproducers, nested-shadowing
alpha-equivalence laws, higher-kinded binders, open type/term contexts,
cross-sort substitution, free type-variable preservation, alpha-renaming, and
type preservation for a beta step. `tests/binding_reference_test.ml` adds an
independent locally nameless model for types and terms. It cross-checks bounded
well-kinded type pairs, then compares source terms with quoted representations
across all seven term constructors after checking their inferred types. It also
compares term, type, and type-in-term substitution against reference operations
on scoped forms, including capture-sensitive names, and runs bounded generated
beta steps through the type checker to check preservation.

Module term aliases are checked in their original declaration context, then
Earlier module definitions are represented as shared call-by-name references
for core-only module mains, avoiding repeated copying during composition.
Contextual surface paths still close definitions and use capture-avoiding
substitution, with lexical resolution protecting local binders from imported
names. Type aliases expand through the capture-avoiding `Calculus.subst_ty`
routine. The surface substitution helper used in `main` still walks names in
source syntax; issue #64 will replace that representation with resolved lexical
identities and expansion scopes.

## Limits

This is a named implementation with local capture-avoiding freshening, not a
resolved-identity or locally nameless AST. The regressions validate concrete
invariants but are not a proof of type safety or a formal correspondence with
the dissertation. Source-level macro scopes and module binder identities are
separate work tracked by issue #64.
