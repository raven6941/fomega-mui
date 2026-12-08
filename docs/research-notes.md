# Research notes: Brown's Fωμi artifact

## Artifact inspected

The eScholarship dissertation is accompanied by the POPL 2017 artifact linked
from the author's chapter page. The artifact includes an Fωμi implementation,
tests, and library-level encodings. Its code and the dissertation agree on the
main representation architecture; the artifact's top-level README includes
some older Fω wording, so the dissertation's Fωμi chapter and
`fomega/lib/Repr.fw` are the more precise references for this work.

## Representation findings

The dissertation's closed representation is `Exp A = ∀V. PExp V A`. `PExp V
A` is a typed, parametric higher-order abstract syntax representation whose
`V` parameter describes free variables. Quantifying over `V` closes a term.
The representation uses a Church/Mogensen-Scott style fold with cases for
variables, term abstraction/application, type abstraction/application, and
fold/unfold. The term abstraction case carries an explicit type equality
proof; quantified types use `IsAll`, `StripAll`, `UnderAll`, and `Inst`
witnesses so library operations can work under and instantiate polymorphism
without kind polymorphism.

The artifact's `isAbs` is a useful first operation to reproduce: it folds over
`Exp A`, returns true for term and type abstractions, and false for the other
constructors. The dissertation's representation is stronger than our present
implementation: our OCaml AST is an ordinary unindexed tagged tree, and the
trusted checker validates it before the experiment in `metaprogram.ml` inspects
it. This is a host-side AST operation, not yet a reproduction of typed
self-representation or a library-defined operation in Fωμi.

## Executable bootstrap experiment

`./bootstrap --is-abstraction examples/abstraction.fw` prints `true`;
`./bootstrap --is-abstraction examples/application.fw` prints `false`. Both
programs are typechecked first. Regression checks cover both answers, along
with capture-avoiding term/type substitution, recursive fold/unfold, and
expected checker failures (see `make test`).

The next step adds a quotation/unquotation probe for **closed terms**.
`quotation.ml` maps term-variable references to de Bruijn indices while
preserving type abstractions, type annotations, and the other core forms.
Unquotation chooses fresh term binder names. `--quote-roundtrip` checks that
the input and rebuilt term have equal types and that re-quotation produces the
same nameless representation. The binder example covers a type abstraction
with nested term binders.

This establishes an alpha-stable serialization property for the current AST;
it does not establish Brown's stronger theorem that a typed representation
contains only valid terms. The representation is not indexed by object type,
does not represent terms open in a typed context, and leaves type syntax
named. The trusted checker validates before quotation and after unquotation.

## Next research step

Replace this checker-then-inspect host operation with a representation whose
validity is enforced by its interface. The current nameless round-trip gives
us a baseline for binder handling. Next compare an OCaml typed-context/PHOAS
encoding against an ordinary tagged AST plus explicit type indices and
equality evidence. Extend quotation to open terms under an explicit context,
then preserve `isAbs` as a benchmark operation for both encodings.
