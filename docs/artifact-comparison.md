# Artifact comparison: bootstrap and POPL 2017

## What we compared

The published artifact archive is the source linked from the authors' POPL
2017 page. The Fωμi implementation lives in its `popl17-artifact` tree. The
archive contains Haskell modules for syntax, parsing, derivations, and
normalization by evaluation, plus object-language libraries under
`fomega/` and test runners for type checking, equivalence, and normalization.
The dissertation's chapter 3 is the reference for Fωμi. Some archive-level
README text still says Fω, so it should not be used alone to identify the
implemented calculus.

## Capability comparison

| Capability | Published artifact | This bootstrap |
| --- | --- | --- |
| Core syntax/checker | Haskell AST, parser, derivation/type checking, normalization/equivalence | OCaml tagged AST, S-expression reader, explicit kind/type checker and evaluator |
| Representation | `fomega/lib/Repr.fw` defines `PExpF`, `PExp`, and `Exp`; constructors carry type equality and quantified-type witnesses | A type-indexed `Exp A` port covers variables, term/type abstraction, and term/type application. It includes all seven constructors and the `IsAll`, `StripAll`, `UnderAll`, and `Inst` witness types with checked witnesses. |
| Structural predicates and measures | `fomega/lib/IsAbs.fw` defines a fold whose abstraction cases return true | An object-language `isAbs` returns true for term/type abstractions and false for variable, term-application, type-application, fold, and unfold cases. `sizeExp` folds over all seven constructors and returns Church `Nat`; CI checks exact identity size and parity across constructor examples. `normalFormExp` recursively rejects term-application, type-application, and unfold-of-fold redexes, including beneath binders. These are scoped analyses, not a general unquoter. `metaprogram.ml` remains a host AST baseline. |
| Library-defined binding and conditional | `fomega/lib/Match.fw` and evaluator libraries use object-language eliminators and derived bindings | A Church-encoded `LetSyntax A B` lowers an `Exp A` rhs and typed continuation; `IfSyntax A` stores a Boolean condition and typed branches for an Fωμi expander that emits `Exp A`. A `when` expander composes the `if` expander with a false default, so the composition itself is an Fωμi term. A generic registry dispatches top-level `if`/`when`, four `let` body shapes, and host-registered callbacks; CI registers `choose` as an alias that invokes the Fωμi `if` expander and rejects an inconsistent callback result. `--trace-expansion` exposes the typed-result check, and `--expansion-fuel` bounds each reduction. For `Exp Bool` results, CLI evaluation uses object-language `weakHead` and a checked host decoder for the two canonical Church Booleans. Other types still execute host-lowered core because a general object-language unquoter is not implemented. The open bridge now supports recursive `if`/`when`/`let`, term and type binders, applications, and core quotation beneath a type binder; a demo checks `TApp` under `TAbs`. Other forms nested in unsupported operand positions and module-local syntax dispatch remain open. See [`docs/open-context-expansion.md`](open-context-expansion.md), [`docs/object-expansion-evaluation.md`](object-expansion-evaluation.md), and [`docs/surface-extension-registry.md`](surface-extension-registry.md). |
| Library-defined data | Artifact libraries encode data and eliminators over recursive types | Test libraries define a Church pair, iso-recursive `Maybe`, and recursive `List` with `nil`, `cons`, `caseList`, and `foldList` as Fωμi terms. `List.length` uses the fold, while a separate imported `List.map` module composes it with constructors. CI checks length parity and both mapped list elements with bounded weak-head evaluation. Restricted host-owned module forms generate checked Church encodings for non-recursive parameterized sums (`Color`, `Maybe`) and same-parameter recursive declarations such as `List A` and branching `Tree A`, each with a μ alias, constructors, and one-layer eliminator. These lower to the same core but do not establish library extensibility. There is no indexed/GADT `data` syntax or generated source pattern matcher. An indexed `Expr A` library distinguishes natural and Boolean literals with Leibniz equality witnesses and adds an `Add` constructor carrying two `Expr Nat` children. Its ordinary Fωμi `caseExpr` eliminator takes a handler for every branch, and `evalExpr` transports results to the requested index. CI directly calls `caseExpr`, checks all three evaluator branches and odd/even addition parity, rejects an integer literal at `Expr Bool`, and rejects a Boolean child passed to `Add`. See [`docs/library-indexed-expr.md`](library-indexed-expr.md) and [`docs/library-data-syntax.md`](library-data-syntax.md). |
| Self-evaluation | `WeakHeadNormalForm.fw` defines recursive `evalV` over `PExp V A` and a closed `eval` wrapper | `weakHeadV` corresponds branch-for-branch to Figure 13's seven-way `matchExp`: variables, both abstractions, and folds are retained; applications, type applications, and unfolds recursively evaluate the demanded child and reduce the matching redex. CI exercises all three redex families and typechecks the evaluator. For generated Boolean results from `if`, `when`, and supported `let`, CLI execution runs the generated `Exp` through this evaluator and decodes its result with a host-side checked Church-Boolean observer. CI also applies a generated `Exp (Bool -> Bool)` with object-language `typed_apply_exp` before evaluation. These are limited decoder paths, not general unquoting for other result types. |
| Program organization | Artifact library uses declarations and `load` statements, with dedicated Fωμi file tests | One core term per file; no declarations, imports, or library loader |
| Regressions | Separate typecheck, equivalence, and normalization test suites | CI exercises core examples, nameless host quotation round trips, checked source-to-`Exp A` quotation, and the object-language representation through fold/unfold |

## Consequence for implementation order

The bootstrap and the artifact overlap on the core calculus, but the artifact
already contains most of the representation operation the project needs to
reproduce. More OCaml-only representation machinery would duplicate that
result without answering whether Fωμi programs can use it. The current
type-indexed port is in `typed_exp.ml` and its checks are in
`tests/typed_exp_is_abs.ml`: it constructs
`PExpF`/`PExp`/`Exp A` for variables, term/type abstractions, and term/type
applications, includes explicit equality and quantified-type witnesses, and
builds `isAbs` as an Fωμi term. A checked host traversal now converts closed
core terms through all seven constructors into `Exp A`; the bootstrap
typechecks each result and evaluates `isAbs` on it. The OCaml test is an AST
builder and quotation bridge; the represented values and `isAbs` run in the
object calculus. The object-language operations now include structural
elimination (`matchExp`), classification (`isAbs`), one represented beta step,
and weak-head evaluation over all seven representation cases. The remaining
quotation work is a derivation-by-derivation comparison with the paper's
meta-level quoter and arbitrary-kind witness generation. A typed
object-language `let` builder also lowers a quoted rhs and continuation to
`app (abs body) rhs`, and its output is typechecked at the expected `Exp B`
index. The CI demos parse `let x = rhs in x`, `let f = rhs in
f arg`, `let f = rhs in λy. f y`, and `let f = rhs in λf. f`. They construct a
Church-encoded `LetSyntax A B` object-language value from quoted terms and
typed continuations, then invoke the Fωμi expander. Each result is compared
with the nameless quotation of the host desugaring. The last example tests
shadowing of the let name by the lambda parameter. This demonstrates a narrow
object-language extension invocation path, but the node stores typed core
values, not raw syntax: OCaml still recognizes the source shape and constructs
the macro arguments. It does not establish user/standard-library
extensibility parity.

The typed representation now also supports a small object-language application
elaborator: `typed_apply_exp` consumes `Exp (A -> B)` and `Exp A`, then returns
`Exp B` using the indexed application constructor. CI checks that the result
index is preserved, that the generated representation agrees with a quoted
core application, and that an argument at the wrong index is rejected by the
object-language checker. This demonstrates a narrow type-directed library
operation; it does not implement general inference, existential packaging, or
user-defined typing rules.

The seven Brown `Exp A` constructors are represented. A host-side checked
quotation bridge covers closed terms with arbitrary type-abstraction kinds;
`quote_exp_in_context`
represents open terms as `∀V. V A₁ -> ... -> PExp V B` using the variable
constructor; CI supplies a typed variable value and runs object-language
`isAbs` on the result. Term-context types must have kind `*`; the PExp path
supports open kind contexts, with CI checking all seven constructors under a
bound type variable. The
dissertation's §3.5 quoter is a meta-level, typing-derivation-guided
transformation, not an object-language quote function. The bridge is an
AST-guided analogue; it generates `T_K`, `StripAll`, and `UnderAll` witnesses
for arbitrary kinds, tested at `*→*` and `(*→*)→(*→*)`. The §3.5 rule cases
have a code-level correspondence table below and executable constructor
coverage both closed and under an open type context; this is not a formal
derivation object or proof of Theorem 3.5.1. The full
`Repr.fw` library is not a drop-in input: it uses named declarations, `load`,
equality helpers, quantified-type witnesses, and object-language fold/unfold
constructors, while this bootstrap accepts one S-expression term. The
object-language operations include structural elimination (`matchExp`),
classification (`isAbs`), represented beta reduction, and recursive weak-head
evaluation over the completed representation. Broader validation of Theorem
3.5.1 and a formal quoter correctness proof remain future work.

## Evaluator port: branch comparison

The artifact's `WeakHeadNormalForm.fw` Figure 13 was compared branch-by-branch
with `weakHeadV` in `typed_exp.ml`. Both dispatch on all seven
`PExpF` constructors. The variable, term-abstraction, type-abstraction, and
fold handlers return the original node. The application handler recursively
evaluates only the function, rebuilds the default application, then uses
`matchAbs` to transport argument/body indices (`sym`, `arrL`, `arrR`) and
continues on the beta reduct. The type-application handler recursively
evaluates the polymorphic operand, rebuilds its default, then uses `matchTAbs`
and `Inst` to continue on the instantiated body. The unfold handler evaluates
its operand, rebuilds an `unfold` default, then uses `matchFold`, `eqUnfold`,
and transitivity to transport a fold payload and continue. These are the three
weak-head redex families, and each has an executable CI case. CI also directly
checks that variables, both abstraction forms, and folds are retained, and
that a neutral application remains an application. The wrapper
quantifies the variable family `V` and applies `evalV` to the instantiation of
`Exp A`, matching the artifact's `eval` wrapper.

## Quoter correspondence audit (§3.5)

The dissertation defines pre-quotation by induction on a typing derivation
`Γ ⊢ e : T`. The bootstrap's `quote_exp_in_context` first obtains `T` from the
OCaml checker (`Calculus.type_of`), then follows the same term constructors.
This is a code-level correspondence audit, not an implementation of the paper's
derivation object or a proof of its theorem.

| Derivation case in §3.5 | Bootstrap case | Evidence and boundary |
| --- | --- | --- |
| Variable | `Var x` resolves `x` through `repr_env`; a free variable becomes `make_var` applied to its supplied `V T` argument. | CI checks an open function context and typechecks the resulting `∀V. V A₁ → … → PExp V B`. Context entries are restricted to kind `*`, as required for term variables. |
| Term abstraction | `Lam` gets its domain and codomain from the checked arrow type, recursively quotes under the extended context, and calls `make_abs`. | CI quotes identity, constant, and nested abstractions; output indices are checked by the representation checker. Fresh names avoid source and context term variables. |
| Term application | `App` obtains the checked arrow type of its function, quotes both children, and calls `make_app`. | CI checks represented identity application and object-language beta reduction; malformed host terms are rejected by `Calculus.type_of`. |
| Type abstraction | `TyLam` checks the result is a universal at the annotation kind, recurses under the kind context, and calls `make_tabs` with generated `IsAll`, `StripAll`, and `UnderAll` witnesses. | CI covers `*`, `*→*`, and `(*→*)→(*→*)` quantifiers. `kind_inhabitant` supplies the higher-kind witnesses. |
| Type application | `TyApp` gets the universal function type, computes the substituted result type, and calls `make_tapp` with generated `IsAll` and `Inst` witnesses. | CI checks ordinary and higher-kinded type applications and their output indices. |
| Fold / unfold | `Fold` and `Unfold` recursively quote their payload and call the corresponding constructor with the indexed recursive family and type. | CI checks quotations for both constructors and validates their representation indices. |
| Type conversion | The AST walker has no separate conversion node; its result is checked against the source type returned by the checker using alpha-aware type equality. | This models the conversion rule at the host boundary, but does not produce or inspect an explicit derivation tree. |

The final representation abstracts over `V` and, for open terms, over one
`V Aᵢ` argument per source variable. `ensure_exp_index` checks the complete
result type after construction. Consequently current tests establish checked
examples of each constructor case, including higher kinds, an open term, and
all seven cases under an open type context. A
table-driven CI check covers closed examples for all seven term constructors
and higher-kinded abstractions/applications, checking both the `Exp T` index
and closedness of each result;
they do not establish completeness for every derivation, uniqueness of
representations, or the dissertation's theorem for all closed well-typed
terms. The OCaml checker, kind-inhabitant generator, and witness constructors
remain trusted parts of this bridge.

The bootstrap differs at its boundary: OCaml builds and checks the Fωμi term
and invokes it using `Calculus.eval_weak_head`; source parsing and quotation
are not yet object-language programs. The bootstrap has no declaration
loader, so the artifact's `let` and `decl rec` syntax is expressed by explicit
applications and derived `fix`. This is structural and test-coverage
correspondence, not a proof that the evaluators are contextually equivalent.
Normalization-by-evaluation and the artifact's broader test suite remain
unported.

The artifact's evaluator uses equality transport (`arrL`, `arrR`, `sym`,
`trans`, `eqUnfold`) to reconcile the indices exposed by matching. Its `let`
forms are syntactic sugar for lambda application, and `decl rec` relies on the
artifact's declaration environment and recursive-definition support. The
bootstrap core has no declaration loader. Its test builder now includes
`matchExp` and the
`matchAbs` specialization and the equality helpers `eqApp`, `eqSym`,
`eqTrans`, `arrL`, `arrR`, and `eqUnfold`. `matchTAbs` selects type
abstractions, and `matchFold` exposes fold payloads. `weakHeadV` uses these to
reduce type applications and unfold-of-fold terms. The Figure 13 branch comparison
is recorded above.

The paper defines `Unfold` by Typecase: it maps `μ F A` to `F (μ F) A`, and
`eqUnfold` follows by applying `eqApp` to that type function. The bootstrap
now implements this definition as `unfold_type_operator` and `eq_unfold` in
`typed_exp.ml`. CI checks the unfolding equation and that
reflexive equality at a recursive type transports to reflexive equality at
its unfolding.

The first slice, **object-language `matchExp`**, is now implemented in
`typed_exp.ml` as a reusable Fωμi term. `isAbs` calls this
eliminator rather than embedding a private fold. CI typechecks `matchExp` and
executes `isAbs` over host-quoted examples for each of the seven constructors;
the abstraction and type-abstraction handlers return true, while the remaining
handlers return false. This is evidence of object-language structural
elimination, not yet an evaluator.

The same test builder now ports `matchAbs` by supplying constant default
handlers for the other six constructors. It checks the call at the represented
term's actual type index and runs both the abstraction and default branches.
An earlier test used the identity representation at the wrong index; correcting
that test setup resolved the apparent reduction failure. The current builder
also contains `eqApp`, `eqSym`, `eqTrans`, `arrL`, `arrR`, and `betaStep`, each
typechecked as an object-language term. Tests check that the type operators select arrow
domain/codomain and that projected equality evidence has the corresponding
type index. Direct AST comparison with `refl` is not a valid reduction check:
the evaluator substitutes term-level beta redexes but does not normalize
type-level applications embedded in term annotations/evidence.

`betaStep` is polymorphic in the representation family `V`. It takes a
represented function and argument at `PExp V (A -> B)` and `PExp V A`, matches
the function, transports the argument and body across the arrow component
equalities, and applies the represented abstraction body. For a non-abstraction
it returns the application representation unchanged. CI checks the result
index and executes identity and constant-function applications, including
substitution beneath an abstraction. It also checks that a function whose
represented root is an application takes the unchanged-application fallback.
These examples compare nameless quotations with expected results.

The builder now defines `weakHeadV` with derived `fix` and a closed `weakHead`
wrapper over `Exp A`. It follows the artifact's cases: recursively evaluate the
function of a term application and reduce it with `matchAbs`; recursively
evaluate a type-application function and reduce it with `matchTAbs`; recursively
evaluate an unfold operand and use `matchFold`, `eqUnfold`, and `eqTrans` to
reduce an unfold-of-fold. Variables, abstractions, and folds are returned
unchanged, and non-redex applications retain their representation. CI runs
term application, type application, and unfold-of-fold examples under the host
`Calculus.eval_weak_head` strategy, checking result types and constructor
classification. The old host `Calculus.eval` normalizes under lambdas and does
not terminate on the recursive evaluator before its argument arrives; the
weak-head driver avoids forcing that body. This is a substantial port of
`WeakHeadNormalForm.fw`; derivation-guided quoter correspondence remains open.
