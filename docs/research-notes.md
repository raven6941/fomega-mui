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
host AST baseline: `Syntax.term` is an ordinary unindexed tagged tree, and the
trusted checker validates it before `metaprogram.ml` inspects it. That
host-side predicate is not typed self-representation or a library-defined
operation in Fωμi.

`tests/typed_exp_is_abs.ml` is a closer port of the artifact's representation
for variables, abstractions, and applications. It builds `PExpF V P A`,
recursive `PExp V A`, and closed `Exp A = ∀V. PExp V A`; term variables use a
parametric variable family. Its
abstraction case carries an explicit Church-encoded type equality witness.
The checker validates the constructors and `isAbs`, then the evaluator runs
`isAbs` on representations at several object-language types. This is the
first object-language typed representation result in the repository.

It remains a subset of `Repr.fw`: type abstraction/application and fold/unfold
cases, quantified-type witnesses, quotation from source derivations, and the
paper's self-evaluator are not yet implemented. The test harness constructs
object-language terms with OCaml AST helpers; `isAbs` itself is checked and
executed by the object calculus.

## Executable bootstrap experiment

`./bootstrap --is-abstraction examples/abstraction.fw` prints `true`;
`./bootstrap --is-abstraction examples/application.fw` prints `false`. Both
programs are typechecked first. Regression checks cover both answers, along
with capture-avoiding term/type substitution, recursive fold/unfold, and
expected checker failures (see `make test`).

The quotation/unquotation probe supports **closed terms** and terms under an
explicit typing context.
`quotation.ml` maps term-variable references to de Bruijn indices while
preserving type abstractions, type annotations, and the other core forms.
Unquotation chooses fresh term binder names. `--quote-roundtrip` checks closed
terms; `tests/quotation_test.ml` checks an open function body under `A : *` and
`g : A -> A`. Both round trips compare input/rebuilt types and require
re-quotation to produce the same nameless representation. The tests exercise
shadowed binders and distinguish the free context variable from a bound
variable.

This establishes an alpha-stable serialization property for the current AST;
it does not establish Brown's stronger theorem that a typed representation
contains only valid terms. The representation is not indexed by object type
and leaves type syntax named. The trusted checker validates against the
explicit kind and term contexts before quotation and after unquotation.
Negative checks reject an out-of-scope de Bruijn index and a free variable
missing from the supplied context.

## Next research step

Extend the object-language representation with the artifact's type
abstraction/application constructors and their `IsAll`, `StripAll`,
`UnderAll`, and `Inst` witnesses. Then add quotation or a small `isAbs`
program source written in normal Fωμi syntax, compare it with the published
artifact examples, and port a weak-head self-evaluator. Add a declaration
loader only after these programs demonstrate which syntax and library-loading
features are necessary.

## Core prerequisite found while extending `Exp`

The artifact's `PExp V` is a recursive type family, `μ (PExpF V)`, with kind
`* → *`. The bootstrap's `TMuOp` is the operator that forms that family from
the recursive operator `PExpF V`. Its kind had been declared as the kind of
the recursive operator itself, which prevented passing the family to the
quantified-type witness `All`. `calculus.ml` now gives `TMuOp` the family
constructor kind, and `tests/typed_exp_is_abs.ml` checks this application as a
regression. The full existing suite passes after the correction.

The same debugging pass found a free/bound variable collision in the
checker’s alpha-equivalence relation: a free variable could compare equal to
a bound variable with the same spelling on the other side. `alpha_equal` now
checks both binding environments, with regressions for that case and for
nested shadowing. These cases pass in `make test`.

An attempted extension of `PExpF` with the artifact's type-abstraction and
type-application cases now gets past that kind error, but the abstraction
constructor still fails the fold payload check. The failure is confined to
the new quantified-type cases and is not retained as a passing demo. The next
step is to compare the generated layer and witness types against
`Repr.fw`/`Eq.fw` at each fold boundary, then add the constructors only once
the `All`, `IsAll`, and `PExp V` types agree. This keeps the gap visible:
type abstractions/applications, their witnesses, quotation from source
derivations, and the paper's self-evaluator remain open.
