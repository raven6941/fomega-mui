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
trusted checker validates it before `src/core/metaprogram.ml` inspects it. That
host-side predicate is not typed self-representation or a library-defined
operation in Fωμi.

`src/core/typed_exp.ml` ports the artifact's seven `PExpF` cases; executable checks are
in `tests/typed_exp_is_abs.ml`:
variable, term abstraction/application, type abstraction/application, and
fold/unfold. It builds
`PExpF V P A`, recursive `PExp V A`, and closed `Exp A = ∀V. PExp V A`; term
variables use a parametric variable family. Term abstraction carries a
Church-encoded type equality witness. Type abstraction/application use
`IsAll`, `StripAll`, `UnderAll`, and `Inst`; the constructors and witnesses
typecheck in the object calculus. `isAbs` returns true for both abstraction
cases and false for variables, applications, fold, and unfold. This is still an AST
builder in OCaml, but the represented values and predicate are checked and
evaluated by Fωμi.

The seven-constructor representation now matches the shape of `Repr.fw`; the
remaining reproduction work is quotation from source derivations and the
paper's self-evaluator.

## Executable bootstrap experiment

`./bootstrap --is-abstraction examples/abstraction.fw` prints `true`;
`./bootstrap --is-abstraction examples/application.fw` prints `false`. Both
programs are typechecked first. Regression checks cover both answers, along
with capture-avoiding term/type substitution, recursive fold/unfold, and
expected checker failures (see `make test`).

The quotation/unquotation probe supports **closed terms** and terms under an
explicit typing context.
`src/core/quotation.ml` maps term-variable references to de Bruijn indices while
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

## Weak-head evaluator slice

`src/core/typed_exp.ml` contains `weakHeadV`, a recursive object-
language evaluator built with derived `fix`. Its application case recursively
evaluates the function head, uses `matchAbs` and equality transport for
abstractions, and preserves a non-abstraction application. CI executes it on a
represented identity application and checks the input/result constructors with
`isAbs`. It also evaluates head type applications using the quantified-type
witnesses and `matchTAbs`, plus unfolds of folds using `matchFold`, `eqUnfold`,
and `eqTrans`. Variables, abstractions, and folds are returned unchanged.

The host `Calculus.eval_weak_head` strategy is needed to run this recursive
program. The existing `Calculus.eval` descends beneath lambda abstractions,
which forces the evaluator's recursive definition before its input is applied.
This is a strategy distinction in the bootstrap, not a result about the
object-language evaluator's termination. The evaluator cases now cover the weak-head redex families in the paper. Next
compare every branch against `WeakHeadNormalForm.fw` and port object-language
quotation. Add a declaration loader only after those programs show which
syntax and library-loading features are needed.

## Checked source-to-`Exp` quotation bridge

`quote_exp` in `src/core/typed_exp.ml` now checks a closed core term and
builds its object-language `Exp A` representation with the seven Fωμi
constructors and quantified-type witnesses. Regression cases cover term and
type abstraction/application plus fold/unfold; each checks the result type and
runs the object-language `isAbs` predicate on the generated representation.
The closed-term bridge supports type abstraction at kind `*`. The companion
`quote_exp_in_context` accepts a term under an explicit context of closed types
of kind `*` and returns `∀V. V A₁ -> ... -> PExp V B`. Each free source
variable is supplied as a value in `V` and inserted with the object-language
variable constructor. CI checks this representation's inferred context and
result indices, then instantiates it with a typed variable and runs an
object-language `isAbs` specialization on the resulting `PExp`. This is an
open, context-parameterized representation rather than a closed `Exp B`.
Before returning, it checks the generated term with the trusted checker and
compares its inferred type to the expected closed `Exp A` or context-indexed
representation type. This makes the result-index claim an executable invariant
on every call, not only a property checked by selected test callers.
The negative regression supplies a valid `Exp (Bool -> Bool)` value with the
claimed source index `Bool` and checks for the guard's specific rejection.

This is a host-side quotation algorithm that emits and checks an
object-language representation. The dissertation's §3.5 quoter is also a
meta-level operation: its judgment maps a typing derivation `Γ ⊢ e : T` to a
pre-representation, then abstracts over the designated variable family to
produce `Exp T` (Figure 3.12 in [Brown and Palsberg's dissertation](https://escholarship.org/content/qt6rn6t4n7/qt6rn6t4n7.pdf?v=lg)). It is not an object-language quote function.
The current bridge is an AST-guided analogue with an executable result-index
check. It constructs `T_K` inhabitants recursively and generates `StripAll`
and `UnderAll` witnesses for the quantifier's actual kind. CI covers
abstractions and applications at kinds `*→*` and `(*→*)→(*→*)`; a
derivation-by-derivation audit and broader coverage remain. The host checker
and traversal remain bootstrap steps; representation constructors and `isAbs`
run in Fωμi. The correctness target is Theorem 3.5.1: every closed
well-typed source term has a closed well-typed `Exp T` representation. The
CI tests check this property for the exercised closed and context-parameterized
examples; they are regressions, not a proof of the theorem.

## Core prerequisite found while extending `Exp`

The artifact's `PExp V` is a recursive type family, `μ (PExpF V)`, with kind
`* → *`. The bootstrap's `TMuOp` is the operator that forms that family from
the recursive operator `PExpF V`. Its kind had been declared as the kind of
the recursive operator itself, which prevented passing the family to the
quantified-type witness `All`. `src/core/calculus.ml` now gives `TMuOp` the family
constructor kind, and the typed representation regression checks this
application. The full existing suite passes after the correction.

An earlier debugging pass found a free/bound variable collision in the
checker’s alpha-equivalence relation. A later P0 review found that nested
binder spellings could still compare at the wrong depth. The current
implementation compares nearest paired binder depths, with focused coverage
for both cases and the reported outer-versus-inner shadowing counterexample.
Type abstraction inference/checking and term substitution across type binders
also have focused capture regressions. The full suite and hosted checks remain
the acceptance gate for these changes.

The derivation-guided quoter's arbitrary-kind witness generation remains
incompletely reproduced by the current kind-`*` host bridge. The
weak-head evaluator covers application, type application, and unfold-of-fold
redexes; the Figure 13 branch correspondence and bootstrap boundary are recorded
in `docs/artifact-comparison.md`. The next representation work is to compare the
host bridge with Figure 3.12's typing-derivation quoter and extend witness
generation to arbitrary quantifier kinds; then continue the library-defined
data and extension experiments.
