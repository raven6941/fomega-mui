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

## Next research step

Replace this checker-then-inspect host operation with a representation whose
validity is enforced by its interface. The next implementation should compare
an OCaml typed-context/PHOAS encoding against an ordinary tagged AST plus
explicit type indices and equality evidence. Before coding the full
representation, define quotation and unquotation for a small fragment and
state the round-trip property being tested. Preserve `isAbs` as a benchmark
operation for both encodings.
