# Research and implementation plan

## Current execution gate

The active implementation order for this exploratory typed-extension plan was tracked in GitHub issue [#62](https://github.com/raven6941/fomega-mui/issues/62). A–H (#63–#70) are complete for their stated bounded gates. Follow-on declaration-protocol work is specified in [the declaration experiment](docs/declaration-extension-experiment.md); repository layout was tracked separately in [issue #138](https://github.com/raven6941/fomega-mui/issues/138). The next project goal is native compilation followed by self-hosting ([issue #141](https://github.com/raven6941/fomega-mui/issues/141)), with runtime and library prerequisites described in [the native compiler roadmap](docs/native-compiler-roadmap.md). These follow-on goals do not add kernel primitives by themselves.

## The top-level question

**Can we build a satisfying, usable language inspired by Racket—small at its
trusted core, extensible through libraries, and centered on metaprogramming—on
top of the sound base developed by Brown and Palsberg?**

The working hypothesis is **yes, with an important boundary**: Fωμi can be the
typed computational core and a basis for typed self-representation and
self-evaluation. A small trusted checker can validate the core program produced
by library-defined extensions. The language should not claim that every macro
is automatically semantics-preserving, or that its type checker can safely be
replaced by arbitrary user code. We need experiments to determine how much of
the reader, elaborator, type-directed transformation interface, and standard
language can themselves become libraries without enlarging the trusted base.

The target is one language with several representations and phases:

1. Uniform surface syntax that is easy to read and construct.
2. Optional library-defined expansion and elaboration.
3. An explicitly typed Fωμi core checked by a small kernel.
4. Typed representations that metaprograms can inspect and transform.
5. Runtime execution of the elaborated core.

The intended Racket-like property is that users can add convenient constructs
as libraries, while the core stays small. The design question is whether typed
representations and a trusted elaboration boundary can provide this property
without requiring users to write a second, untyped macro language. In
particular, minimizing the kernel is not enough if a large compiler-owned
elaborator still grants privileged access to standard-library forms.

## Success criteria

The project should measure these separately. They are hypotheses to test, not
properties already achieved by the bootstrap.

| Criterion | Evidence required |
| --- | --- |
| Kernel minimality | The trusted checker/evaluator stays close to the published Fωμi calculus; every added primitive has a stated reason. |
| Language minimality | Common constructs such as binding forms, data declarations, and pattern matching are supplied by libraries where possible. |
| Extensibility parity | A standard library author and an ordinary user have the same extension mechanisms and no hidden compiler hooks. |
| Metaprogramming uniformity | Expansion and typed transformations are ordinary programs in the object language, with explicit resource limits. |
| Compositionality | Independently written extensions compose without depending on expansion order accidents or private compiler APIs. |
| Typed metaprogramming | A library can inspect or transform a typed representation while preserving the guarantees its interface claims. |

An implementation may achieve kernel minimality while failing language
minimality or extensibility parity. Report those outcomes separately.

### Current status

| Criterion | Status | Current evidence |
| --- | --- | --- |
| Kernel minimality | Partial | OCaml Fωμi seed and CI exist; `--fuel` bounds full reduction, and `--weak-head --fuel` bounds the opt-in weak-head strategy. PR #72 fixes the P0 nested-binder alpha-equivalence, type-abstraction capture, and cross-sort term-substitution cases; focused tests also check public contexts and post-substitution module closure/type. Rule correspondence and completeness against the artifact still need review. |
| Language minimality | Early fragment | Typed `let`/`if` have narrow S-expression adapters; Church pair, iso-recursive `Maybe`, recursive `List`, indexed `Expr A`, and a filter/map query pipeline are library terms. Host lowering supports non-recursive parameterized sums and restricted one-parameter recursive data with same-parameter recursion, checked μ aliases, constructors, and one-layer eliminators. CI exercises List and branching Tree with two recursive fields. Indexed data syntax and general user-defined declaration forms remain absent. |
| Extensibility parity | Advancing experiment | [`docs/trusted-boundary.md`](docs/trusted-boundary.md) inventories the current kernel, host bridge, and module-loader responsibilities. `syntax-object/v1` checks expression/type operands in caller contexts and supports one scoped `(bind $name $body : A => B)` operand. CI checks `let-one` shadowing and rejects an ill-typed body/non-identifier binder; it also composes independently imported `let-one` and polymorphic `unless` in both nesting orders beneath term/type binders, returning polymorphic functions and checking Church-encoded List and Pair results. A helper-collision client puts `let-one-exp` and `unless-exp` in caller scope. [`standard-object-syntax.fw`](examples/modules/standard-object-syntax.fw) supplies explicit typed `let`, `if`, and `when` forms through the same v1 registry, with legacy adapters disabled in CI; its nested demo runs through the object-language Boolean evaluator. Paired ill-typed standard/user clients compare caller-context type diagnostics after removing source locations. PR #109 publishes the checked representation API as `builtin:typed-exp/v1`. `(generated-only)` provides reference-free root/nested Boolean execution and polymorphic generated-function application. Host descriptor parsing, typed seed generation, binder resolution, and gradual source-authored migration remain. |
| Metaprogramming uniformity | Early experiment | `matchExp`, `isAbs`, `sizeExp`, `normalFormExp`, Church-encoded `LetSyntax`/`IfSyntax`, `when`, the module-authored `expand-unless`, and `let-one`'s handler run as Fω terms. The `(generated-only)` v1 path checks and evaluates reference-free typed `Exp` artifacts for Church `Bool`, at the root, nested under `if`, and inside an open term context; ordinary handlers also compose generated Pair and recursive List results through `typedApplyExp`, with only the final Bool observed by the host. Pair root and open-context demos return typed-Exp weak-head observations without decoding a host Pair value. A new under-binder demo uses `typedApplyExp` to construct a generated application of a bound function and returns its Pair result as an encoded observation. The host still parses descriptors and resolves binder identity. |
| Compositionality | Early evidence | `when` and module-authored `expand-unless` compose the object-language `if` expander; `let-one` and v1 `unless` are independently imported and compose in both nesting orders under term/type binders. Cross-import clients check polymorphic function results, and separate clients check Church-encoded List and Pair results. Reference-free `generated-pair` and `generated-list` results compose with `generated-apply` and execute through `typedApplyExp`, with no container-specific host decoder. `standard-object-syntax.fw` declares `let`, `if`, and `when` through the public typed-handler path with legacy adapters disabled in CI. `list-map-lib.fw` and `list-filter-lib.fw` build on `foldList`, and `query-lib.fw` composes filtering and mapping as a runtime DSL. Caller/helper-name collisions and paired user/standard diagnostics are covered in CI; source migration and trusted-boundary questions remain. |
| Typed metaprogramming | Partial fragment | All seven `PExpF` cases and equality/quantified-type witnesses are type-indexed and checked; `typed_apply_exp` preserves its output index, and recursive `Expr A` uses equality witnesses for Nat/Bool literals and addition. Object-language `sizeExp` folds over all seven represented term constructors; `normalFormExp` checks redexes at the root and recursively beneath binders. CI checks size parity across constructors, exact identity size, normal forms and nested redexes, type preservation, addition parity, rejection of an integer literal at `Expr Bool`, and rejection of a Boolean child passed to `Add`. Object-language `betaStep` and `weakHeadV` cover term application, type application, and unfold-of-fold weak-head reduction. PR #73 adds the initial independent locally nameless reference tests: bounded well-kinded types and checked term quotation across all seven constructors, including generated open contexts. PR #89 adds bounded term/type substitution comparisons against the nameless model and generated beta-step preservation checks. PR #130 adds a deterministic generator covering 225 checked typed terms and 75 same-type shrinks across all seven constructors and proper/higher-kinded open contexts. PR #133 adds 25 generated nested beta reductions checked against direct de Bruijn substitution and type-preservation observations. PR #134 adds independent nameless type inference for those 225 generated terms across the same contexts, including polymorphism and recursive types; its intentionally bounded reference kinding/normalization rejects Typecase-heavy terms. PR #135 adds 75 generated weak-head observations across term beta, type beta followed by term beta, and unfold-of-fold, compared against an independent nameless evaluator with direct index substitution. G's bounded evidence gate is complete; broader Typecase coverage, randomized/failure shrinking, and a mechanized theorem remain follow-on work. The branch-by-branch Figure 13 correspondence is now recorded in
[`docs/artifact-comparison.md`](docs/artifact-comparison.md); it is structural
comparison with executable coverage, not a semantic-equivalence proof. The
host quoter is an AST-guided analogue of §3.5; `docs/artifact-comparison.md`
records each derivation case and its implementation. CI checks its seven
constructor cases under an open type context, including `TApp` beneath `TAbs`,
as well as higher-kind quantifiers at `*→*` and `(*→*)→(*→*)`. This is bounded
executable coverage, not a derivation object or proof of Theorem 3.5.1; broader
theorem validation remains. |

PR #126 adds a bounded source-context generator for a user extension. It places
extension calls in module definitions and mains, alternates nested term and
type binders with applications, and includes nested extension composition.
Each generated module is checked by the production path, while expected
Boolean observations are fixed by the test cases; no compiler change is needed
for these combinations. This advances #69's composition work but is not an
independent generated binding model.

PR #129 adds the planned unseen-extension/context check using a new test-only
`prefer-no` surface handler. It composes with `choose` in a module definition
and main under term and type binders and applications; four modules exercise
ten `choose` rewrites and two `prefer-no` rewrites with independently fixed
Boolean outcomes. This checks the shared dispatcher without production edits,
but does not close the broad independent model, shrinking, or full #69 gate.

PR #130 extends the independent nameless binding model's bounded typed-term
generator to all seven term constructors over both proper-kind and higher-kinded
open type contexts. It checks each generated term against the production
checker and quotation, then considers structural subterms and validates those
with the same type before checking their independent quotation. The current
deterministic run covers 225 checked terms and 75 same-type shrinks. This is
useful differential and metamorphic coverage, but is still a bounded generator:
it is not randomized/property-based testing, does not shrink failing cases
automatically, and is not a proof of type preservation or quotation correctness.

PR #133 adds generated beta-redexes for every type input in those proper- and
higher-kinded contexts. Each redex substitutes a closed identity beneath an
additional term binder, compares production weak-head reduction with direct
nameless index substitution, and checks the before/after type. The current
generator exercises 25 reductions. This widens bounded preservation evidence;
it is not a general evaluator oracle, type inference implementation, or proof.

PR #134 extends that same deterministic 225-term generator with a small
independent nameless inferencer. It checks the expected type by deriving it
from bound-term indices, independently kind-checking the generated type
fragment, and comparing types after reference β-normalization. The covered
fragment includes all seven term constructors, open term/type contexts,
higher-kinded variables, polymorphic application, and the generated recursive
family. Typecase-heavy type expressions are explicitly outside this reference
checker. This reduces reliance on fixture-supplied types and the production
checker, but does not establish general inference, full rule correspondence,
or a theorem. PR #135 adds the bounded evaluator observations described below.

PR #135 adds an independent bounded weak-head evaluator over the nameless
representation. Across each of the 25 proper- and higher-kinded open type
contexts, it compares production evaluation against direct nameless index
substitution for a nested term beta, type beta followed by term beta, and
unfold-of-fold. These 75 observations are a bounded differential check, not a
general evaluator proof: replacements are closed in the generated cases, the
reference type equality/kinding fragment still excludes Typecase, and no
unbounded observation is attempted. Together with the generated nameless
inferencer and unseen-extension/context composition checks, this meets G's
bounded acceptance gate; see issue #69's acceptance review. Broader Typecase
coverage and formal proof remain separate future work.

PR #127 extends the independent nameless binding oracle with direct index
substitution for root reductions. It compares term beta under a shadowing
binder, type beta where the bound type appears in a term annotation, and
unfold-of-fold with the production weak-head result, then checks type
preservation. This remains bounded evidence, not a derivation proof or broad
typed-term generator.

PR #74 begins the source/scope substrate: `Parser.parse_located` retains
end-exclusive spans for every parsed atom and list, and the module loader
canonicalizes existing paths for cycle checks and diamond-import identity.
PR #84 carries the main expression's file/span into CLI compilation errors and
module-main typechecking errors. This is root-expression location support, not
per-node provenance: lexical IDs, nested expansion-origin propagation, and
source spans on generated syntax remain open under #64. The follow-on resolver
change assigns distinct internal names to lexical term/type binders and has
focused tests for shadowing and let scope; it does not yet attach identity and
origin records to each syntax node. PR #86–#88 attach the module main call-site span and syntax-definition locations to expansion and typechecking failures. PR #90 adds template use-site locations for nested macro calls generated by a template. PR #92 (merged) adds a compilation-local per-node origin map from parser through lexical rewrites, core lowering, module imports, macro expansion, and typechecking. Template nodes retain template spans, caller operands retain call-site spans, and nested macro traces carry each definition/use pair. `docs/source-origins.md` records focused executable examples and limits. PR #93 adds direct regressions for an ill-typed caller operand and a valid hygienic template nested under term and type binders. PR #94 adds a transitive import diamond and local shadowing of an imported prelude name. PR #95 adds a direct assertion that repeated `(fresh hint)` uses in nested invocations receive distinct generated names. Issue #64 is complete; some synthetic/type/runtime nodes still use fallback or lack mapping, so provenance remains a documented limitation rather than a claim of complete source mapping.

Work package #65 is complete: PR #96 merged the explicit context and recursive
traversal for the seven core forms, derived `fix`, and `let`/`if`/`when`,
including actual-kind checking for type application. PR #97 routed module
`main` and surface-form-bearing definition bodies through that traversal and
resolved aliases in their annotations. PR #98 exercises the same shared
`choose` callback in every supported term position and in both module
definitions and `main`, checking expected-type delivery, alias resolution,
and the object-evaluator result. The four-shape let bridge is no longer needed
by compiler entry points, though its standalone research helper remains.
The legacy closed-`Exp` callback remains a compatibility path. PR #106 moves
standard `let`, `if`, and `when` through the module-authored typed-handler API;
the remaining #67 parity conditions are now recorded as complete in that
issue. Issue #65 records the completed acceptance matrix.

Work package #66/D is complete for the declared typed-Exp fragment (see the
acceptance review in issue #66). Work package #67/E is complete for its shared
handler/parity contract (see the issue acceptance review); its typed
object-syntax contract is recorded in #99 and
[`docs/typed-syntax-protocol.md`](docs/typed-syntax-protocol.md). The proposed v1 starts in explicit check mode and defines typed expression,
kinded type-argument, and scoped binding operands. PR #100 begins the
implementation: `syntax-object/v1` accepts leading kinded type descriptors
and an ordered list of explicitly typed expression operands, derives and
checks the handler signature, and checks its declared result against a
reference expansion. A function operand with a module `Bool` alias and a
rejected mismatched operand are in the examples suite. PR #102 adds kind-checked
type arguments. PR #103 adds invocation-context compilation for expression
operands and type arguments, with term-capture and type-binder regressions.
PR #104 adds a single scoped binding descriptor, binder identity resolution,
`Exp (A -> B)` handler operands, and a library-authored `let-one` demo under
shadowing term/type contexts. The next increment composes the independently
imported `let-one` and v1 `unless` libraries in both nesting orders beneath
term/type binders; separate demos check List and Pair results. It fixes
descriptor-type substitution occurring before operand insertion and makes
quotation compare type indices modulo type β-equivalence. PR #106 defines
standard `let`, `if`, and `when` through `syntax-object/v1`, then disables
their compiler-owned adapters in CI for a nested composition. This proves a
common dispatch/checking route for the explicit typed surface. PR #107 adds
caller/helper-name collisions (`let-one-exp` and `unless-exp`) to the
cross-import client. PR #108 compares standard and user operand type errors
with source locations removed. PR #109 publishes checked representation types,
witness types, constructors, eliminator, typed application, and inspection
helpers as `builtin:typed-exp/v1`, with an ordinary module import demo. The
generated seed terms are typechecked on import. Gradual source-authored
migration, finer expansion diagnostics, and the remaining trusted-boundary
questions are still open; these remain later extensibility work after #67's
protocol gate.
PR #75 moves the mutable surface registry into a fresh per-compilation session.
PR #76 snapshots syntax definitions' visible term/type environments, resolves
template helpers before inserting caller operands, and includes a macro-name
trace in nested expansion-shape errors. PR #78 adds automatic freshening for
template-introduced `lam`, `let`, and `tlam` binders, plus explicit
`(bind $name)` caller binding and rejection tests for implicit/malformed
binding. These host rewrites use unique string names, not first-class lexical
identities; per-node origin records and source-located type errors remain open.

An imported `Maybe` library now defines a recursive type operator, `none` and
`some`, and `caseMaybe` as ordinary typed declarations. Separate consumer
modules execute each eliminator branch; [`docs/library-maybe.md`](docs/library-maybe.md)
records the encoding and its limits. This demonstrates checked module-level
library code over `μ`, `fold`, and `unfold`, but it does not implement generated `data` declarations, pattern-matching syntax, or CLI-dispatched
object-language macros. The indexed `Expr A` library has one recursive addition
constructor and equality-based index refinement; it is not a general GADT
facility.

## Design principles

- **Keep the seed ordinary.** The OCaml bootstrap uses tagged algebraic data
  types and an explicit object-language checker. Initially avoid OCaml GADTs,
  finally tagless encodings, and advanced host-language reflection that could
  hide missing capabilities in the object language.
- **Treat representation as an object of study.** A tagged AST is useful for
  the bootstrap and diagnostics. It is not automatically the final typed
  metaprogramming interface. Compare it with Brown and Palsberg's typed,
  higher-order representations and their Fωμi encodings.
- **Preserve a small trusted boundary.** Expansions may be powerful, but their
  result must pass the trusted kind and term checker. Type preservation does
  not imply semantic preservation; each transform needs a stated contract.
- **Separate surface syntax from core syntax.** User-facing constructs such as
  declarations, data types, and pattern matching should lower to core forms.
  A construct should not become primitive merely because it is convenient.
- **Use one programming language across phases if the evidence supports it.**
  Compile-time and run-time are different phases, but should ultimately use the
  same language and libraries. Keep the initial OCaml implementation as a
  bootstrap seed, not as the permanent metaprogramming language.
- **State the guarantees precisely.** Brown and Palsberg's Fωμi is type-safe
  and has decidable type checking, but its derived `fix` allows diverging
  terms. Do not describe the whole language as strongly normalizing. Typecase
  is intensional type-level computation; it is not unrestricted run-time type
  reflection or a dynamic type checker.

## Current starting point

The repository currently has an OCaml implementation of Fωμi's core forms:
Fω kinds and polymorphic terms, iso-recursive types, `fold`/`unfold`,
`Typecase`, and derived `fix` syntax. The generic S-expression reader feeds
single terms and a partial module loader. `make test` exercises the identity,
Typecase, fixpoint, representation, extension, and module examples; GitHub
Actions runs the suite on pushes and pull requests. The CLI offers opt-in
fuel-bounded full evaluation (`--fuel STEPS`) and CI verifies that the
diverging derived fixpoint reports exhaustion.

This is only the bootstrap seed. The main research contribution has not yet
been reproduced: a typed self-representation, operations on that
representation, and a self-evaluator. The reader also has no module or
declaration system, user-defined macro API, source locations, or self-hosted
elaborator. The published artifact has been compared with the bootstrap in
[`docs/artifact-comparison.md`](docs/artifact-comparison.md), and a
type-indexed `Exp A` port with all seven constructor cases, witnesses,
object-language `isAbs`, and a recursive weak-head self-evaluator now executes
in the bootstrap. CI covers its application, type-application, and
unfold-of-fold redexes, and the branch structure has been compared with Figure
13 of `WeakHeadNormalForm.fw`. A checked OCaml bridge quotes closed core terms
into `Exp A` and open terms under explicit term contexts into
`∀V. V A₁ -> ... -> PExp V B`. An object-language `isAbs` specialization
classifies such an open representation after it receives a typed variable
value. The dissertation's §3.5 quoter is a meta-level transformation guided
by typing derivations, not an object-language operation. The bridge generates
`T_K` inhabitants and `StripAll`/`UnderAll` witnesses for arbitrary kinds,
with CI examples at `*→*` and `(*→*)→(*→*)`. Its AST traversal still needs a
derivation-by-derivation correspondence audit and broader validation against
Theorem 3.5.1.

## Architecture to investigate

### Two syntax representations

Use two representations if experiments confirm that each has a distinct job.

| Representation | Purpose | Key questions |
| --- | --- | --- |
| `Syntax` | Surface forms, declarations, unresolved names, and new library-defined constructs | How are names, source locations, and macro scopes represented? Can users add forms without changing the reader? |
| `Exp A` | Elaborated, explicitly typed core expressions of type `A` | Does the paper's representation support open terms, useful inspection, and composable transformations? Which inhabitants are valid quotations? |

Candidate interfaces (schematic; contexts, errors, kinds, and modules are
omitted):

```text
expand    : Syntax -> Syntax
infer     : Γ -> Syntax -> Result (exists A. Exp A)
check     : Γ -> Syntax -> A -> Result (Exp A)
transform : forall A. Exp A -> Result (Exp A)
```

`expand` can add syntax and normalize surface forms. `infer` packages an
inferred type existentially. `check` elaborates against an expected type.
`transform` expresses the useful baseline contract that a transformation
preserves the type index. These signatures are hypotheses, not promises that
Fωμi already provides all the required existential packaging or context
operations.

### Binding and hygiene

Test whether the representation can express open terms using typed contexts and
binders, and whether transformations can introduce bindings safely. Avoid
string substitution as the eventual binding model. Compare nameless indices,
typed contexts, and the paper's higher-order representation. Decide how
macro-introduced names avoid capturing user names, and how user syntax can
intentionally refer to a binding at the call site.

### The trusted elaboration boundary

There are at least three levels of extension, with different proof obligations:

1. **Syntax expansion:** a library rewrites `Syntax` to `Syntax`; the core
   parser/checker handles the result.
2. **Typed-core transformation:** a library maps `Exp A` to `Exp A`. This
   preserves the type index, but still needs a semantic contract and tests.
3. **New typing/elaboration rules:** a library participates in inference,
   expected-type checking, or binding introduction. The trusted kernel must
   validate the elaborated core, or the extension must provide evidence the
   kernel can check. A user hook must not be able to assert an unchecked type.

Determine which common language features fit in each level. Algebraic data
types, pattern matching, and new binding forms are useful stress tests because
they affect type declarations, constructors, scopes, or expected types.

## Milestones

Each milestone should end with a runnable demo and automated regression checks.
Only move on when its exit criteria are met; revise the design when the
representation blocks a realistic use case.

### Execution order

The milestone headings below follow the revised execution order:

1. Validate the OCaml seed and compare it with the published artifact.
2. Complete the central object-language `Exp A` representation experiments.
3. Invoke a small Fωμi expansion program on a real surface form.
4. Supply binding and data capabilities as libraries; test GADT-like forms.
5. Generalize the demonstrated extension needs into modules and public APIs.
6. Self-host the supported expansion/elaboration subset.

Do not grow the OCaml-only AST inspection path beyond its role as a baseline.
If an object-language experiment blocks on missing syntax or loading support,
implement the smallest enabling change and record its effect on the trusted
feature boundary.

### 0. Stabilize the OCaml seed

**Progress:** Full β-reduction remains the default strategy. The CLI now offers
`--fuel STEPS` for an explicit bound on evaluator node visits, including work
after substitution; CI checks a terminating identity under a budget and checks
that the derived divergent fixpoint reports exhaustion. An opt-in
`--weak-head --fuel STEPS` strategy leaves arguments and abstraction bodies
unevaluated until demanded; CI checks both fuel exhaustion on a divergent
fixpoint and recursive `List.length` examples under a Church-Boolean observer.
The default invocation can still diverge by design. Reader-level malformed-parenthesis errors now
report line and column, with CI checks for unclosed and unexpected closing
parentheses. Grammar-constructor and type errors do not yet preserve source
locations; structured diagnostics and a checker/evaluator correspondence audit
remain open.

**Work**

- Document the implemented Fωμi syntax and the correspondence to the
  dissertation's grammar and rules.
- Split syntax, parsing, kind checking, normalization/equivalence,
  term-checking, and evaluation into testable modules.
- Add structured parse/type errors and source spans before a larger surface
  language depends on diagnostics.
- Decide and document the evaluator's reduction strategy. The dissertation
  specifies full β-reduction; retain that behavior or make any change explicit.
- Keep explicit fuel limits on full and weak-head evaluation demos so a `fix`
  program cannot hang the CLI or CI indefinitely.

**Demos**

- Polymorphic identity and higher-kinded type operators.
- `Typecase` selecting the domain/codomain of arrow types and handling a
  quantified type without variable capture.
- A folded recursive value and its unfolded form.
- A `fix` term that type-checks without evaluating, and a fuel-bounded run that
  reports exhaustion rather than hanging.

**Tests**

- Accept valid kind and term derivations; reject wrong kinds, bad applications,
  malformed folds, and invalid unfolds.
- Check type β-equivalence and alpha-equivalence under `forall` and type lambdas.
- Exercise capture-avoiding substitution for both term and type variables.
- Check the `Typecase` arrow, universal, and recursive reductions, including
  the quantified-case freshness condition and the nonmatching fallback.
- Check `unfold F A (fold F A e)` reduces to `e`, and test evaluation under
  binders and in both sides of applications.
- Add a timeout/fuel regression for nonterminating `fix`.

**Exit criteria**

The checker and evaluator have explicit rules, the current examples are
regression cases in `make test`, and invalid examples fail with useful
diagnostics. The implementation's guarantees and limits are documented.

### 1. Reproduce the dissertation's Fωμi artifacts

**Progress:** Artifact comparison is recorded in
[`docs/artifact-comparison.md`](docs/artifact-comparison.md), and details are
in [`docs/research-notes.md`](docs/research-notes.md). Closed and open
host-checked nameless quotation are CI-tested baselines. An object-language
`Exp A` port with all seven constructors and equality/quantified-type witnesses
typechecks and executes in CI. A host-side checked quotation bridge emits
`Exp A` values for closed core terms and context-parameterized `PExp V B`
representations for open terms. It checks each emitted value with the trusted
checker against its source type index. A negative regression passes a
valid representation with a deliberately wrong claimed index and checks that
the guard rejects it. The dissertation's §3.5 quoter is itself meta-level and
derivation-guided; this traversal is an AST-guided analogue. It constructs
`T_K` and quantifier witnesses for arbitrary kinds, tested at `*→*` and
`(*→*)→(*→*)`. The evaluator portion is reproduced as a branch-corresponding
weak-head fragment. The ordinary object-language `sizeExp` operation counts
represented syntax nodes by folding over all seven constructors. CI checks
parity for examples covering every constructor and the exact count for the
two-node identity term. `normalFormExp` recursively inspects all seven cases
and rejects term, type-application, and fold/unfold redexes; CI checks
representative terms including a redex under a binder. This predicate does
not classify type-level redexes inside annotations or eta-normality. The
normal-form suite also rejects a type-application redex beneath a type
abstraction. The milestone remains open for a derivation-by-derivation quoter
audit and broader artifact validation. See
[`docs/object-language-size.md`](docs/object-language-size.md) and
[`docs/object-language-normal-form.md`](docs/object-language-normal-form.md).

**Work**

- Read the dissertation's representation and self-evaluation chapters alongside
  the accompanying artifact; record any differences between artifact and
  prose.
- Compare the artifact's parser, declaration/loading model, representation
  libraries, and test programs with the current bootstrap before building
  overlapping infrastructure. Prefer running a small adapted library directly
  in Fωμi over adding a second sophisticated OCaml representation.
- Reproduce the paper's encodings of simple data, type equality, and typed
  expressions. Keep host OCaml ADTs ordinary and tagged; encode or derive the
  object-language structure explicitly.
- Implement the paper's quotation/self-representation and evaluator operations
  incrementally rather than starting with a general macro API.
- `matchExp` is a checked object-language eliminator used by `isAbs`, and
  `matchAbs` selects abstraction/default handlers when called at the
  represented expression's actual result-type index. Object-language `eqApp`,
  `eqSym`, `eqTrans`, `eqUnfold`, arrow equality projections (`arrL`/`arrR`),
  `betaStep`, and recursive `weakHeadV` now typecheck. CI executes represented
  identity and constant-function applications, checks substitution beneath an
  abstraction and the non-abstraction fallback, and exercises application,
  type-application, and unfold-of-fold weak-head redexes. It checks result
  indices and uses object-language matchers to classify results. Variables,
  abstractions, and folds are retained as non-redex weak-head forms. The object
  evaluator itself runs
  under the new host weak-head strategy; the older host `eval` descends under
  lambdas and does not terminate on the recursive evaluator before application.
  The object language preserves unreduced
  type-level expressions inside term syntax, so evidence checks compare
  normalized types and nameless quotations rather than raw term ASTs. The
  inspected artifact's
  `WeakHeadNormalForm.fw` depends on `matchExp`, equality transport, `let`, and
  recursive declarations; adapt the library terms to the current builder and
  derived `fix` instead of implementing the artifact's loader first. See
  [`docs/artifact-comparison.md`](docs/artifact-comparison.md) for the
  implementation status and dependencies.
- State whether the operation is a self-recognizer, an unquoter, or a
  self-evaluator. Define the representation function and correctness property
  before using the word “interpreter.”

**Demos**

- Represent a small well-typed Fωμi term and recover/check its represented type.
- Inspect whether a represented term is an abstraction or application.
- Compute its size and test whether it is in normal form.
- Evaluate a represented term at the represented-program level, so later
  transformations can consume the result without leaving the representation.

**Tests**

- Type-check the paper's representation constructors and operation definitions.
- Round-trip every supported paper example: `unquote (quote e)` is equivalent
  to `e` under the specified relation.
- For type-directed transforms, check the output index/type is preserved.
- Test self-application only where the paper establishes it, and check the
  exact claimed equality or evaluation result.
- Add negative cases for ill-typed representations and note any representable
  inhabitants that are not quotations of source terms.

**Exit criteria**

The relevant dissertation results have executable reproductions, each with a
precise representation and correctness condition. Differences from the paper
are recorded instead of hidden behind a matching demo output.

### 2. Invoke a minimal object-language extension

**Progress:** A restricted end-to-end typed `let` bridge now runs in CI. The
reader parses `(let (x A rhs) body)` for four body shapes: `x`, `(app x arg)`
when `arg` is closed, `(lam (y B) (app x y))`, and `(lam (x B) x)` where the
lambda shadows the let name. The OCaml adapter quotes terms and supplies an
object-language continuation to a Church-encoded `LetSyntax A B` value. The
lambda cases exercise binding and shadowing under a newly introduced
object-language abstraction. An Fωμi expander consumes the syntax value and
returns `app (abs body) rhs`; tests check its `Exp B` type and compare it
against the nameless quotation of the host desugaring. A negative application
case rejects a non-function binding before expansion, and the CLI regression
confirms the trusted core checker rejects the same ill-typed source program.
The core `Parser.term` also accepts `let`. The object-language syntax node
stores typed `Exp` values rather than raw syntax, and the host still owns
source shape matching, quotation, continuation creation, and invocation.
The representation constructors, checked quotation builder, and object-language
let/if/when terms now live in reusable `src/core/typed_exp.ml`, with a restricted host
invocation bridge in `src/core/surface_expansion.ml`. The CLI dispatches four top-level
`let` body shapes, `if`, and `when` through the Fωμi expanders. It checks the
generated `Exp` index and compares it with trusted host lowering; `when`
composes the `if` expander with a false default. CI covers true/false outcomes
and rejects non-Boolean conditions and mismatched branches. `--trace-expansion`
exposes the checked path. `--expansion-fuel` gives separate session-owned
counters to object-language term-node visits and syntax-template rewrite
steps. Nested calls share each phase's counter, and exhaustion reports the
phase and consumed/allowed units. Regressions show nested expansion succeeds
at 5000 visits and exhausts at 3000, where the previous per-evaluation budget
reset succeeded; a recursive template exhausts at a caller-specified 12-step
limit. Host typechecking, normalization, surface rewriting, imports, and output
size remain unaccounted; see [`docs/resource-accounting.md`](docs/resource-accounting.md). Closed
expression positions now recursively
dispatch `if`, `when`, and supported `let` forms, with demos for nested
conditionals, a macro in a `let` rhs, and a macro in an application argument.
The open-surface compiler now recursively handles `if`/`when`, nested term and
type lambdas, applications, `tapp`, `fold`, `unfold`, and library `let` under
binders. A nested type-application demo contains an object-language
conditional in its function operand. The open quotation traversal accepts the
kind context and CI checks all seven constructors under an open type context.
The derived `fix` abbreviation is not yet traversed beneath binders.
The object-language
`let_pexp` worker applies its rhs to a PExp continuation, whose body composes
`when` with `if`. The checked `quote_pexp_in_context`
traversal maps source variables to their `PExp` callback values, while
object-language `if_pexp` builds conditionals and `when_pexp` composes with
false. CI applies generated functions at multiple Boolean arguments and checks
the results. CLI `--check` covers nested extension calls in an application
operand, a `when` composed with nested `if`, and a `let` binding that composes
both forms. General object-language extensions under binders remain open. See
[`docs/open-context-expansion.md`](docs/open-context-expansion.md). The CLI now runs a generated top-level `Exp Bool` through
the object-language weak-head evaluator and uses a checked host decoder for
canonical Church Booleans as the runtime result. CI asserts this path for both
branches of `if` and `when`, and for a `let` returning `true`. CI also applies
a generated `Exp (Bool -> Bool)` from a `let` with object-language
`typed_apply_exp`, then evaluates both Boolean inputs through `weakHead`. This
is a first execution slice: non-Boolean
results still use host lowering, the printed program form is the host lowering,
and the checked decoder is not a general `Exp` unquoter. See
[`docs/object-expansion-evaluation.md`](docs/object-expansion-evaluation.md).
The generic dispatcher now uses an extension registry rather than matching
only the three built-in names. A registered OCaml `choose` callback delegates
to the object-language `if` expander in CI; ill-matched object/core outputs are
rejected at the validation boundary. This is still compiler-trusted OCaml
registration, not an extension API users can author in Fωμi. See
[`docs/surface-extension-registry.md`](docs/surface-extension-registry.md).

Modules can also import `builtin:typed-exp`, define a checked Fω function that
consumes and returns `Exp Bool`, and bind it to a two-operand
`(syntax-object ...)` declaration. The CLI quotes closed Boolean operands,
invokes that module term, checks its output against a host-compiled reference
expansion, and executes the resulting representation through the object
evaluator. CI checks both branches of an imported `unless` extension and
rejects a handler that returns a forged constant. This is object-language
authored, but it is constrained to closed Boolean arguments and a required
reference template; it is not a general syntax extension API. See
[`docs/object-language-syntax-modules.md`](docs/object-language-syntax-modules.md).
This meets the minimal end-to-end extension criterion for a constrained
two-Boolean form: a module-authored Fω term produces an `Exp Bool`, both
branches run through the object evaluator, and the host reference/quotation/
checker responsibilities are documented. General typed syntax data, open
contexts, and a reference-free expansion protocol remain open.

The constrained end-to-end path is established. Generalize it from evidence:
keep the reader and trusted checker as the bootstrap boundary, and move only
the parsing, quotation, and reference-compilation responsibilities that can
be expressed and checked safely in the object language.

**Work**

- Define a small syntax-data type for a restricted expression fragment and
  conversions between parsed forms and its object-language representation.
- Implement one expansion function as an ordinary Fωμi term and invoke it
  during compilation, then typecheck and run the expanded result.
- Start with an expansion that changes a real binding form, such as a library
  `let` lowering to lambda application; do not count identity expansion as the
  end-to-end demonstration.
- Track the host-only parsing, serialization, invocation, and checking steps.
  State which of these are temporary bootstrap support and which are required
  privileges in the proposed language.

**Demos**

- An object-language macro receives a `let` syntax value and returns the
  equivalent lambda/application syntax.
- A program using the form expands and evaluates to the expected result.
- A malformed expansion is rejected by the trusted parser/checker with a
  useful source-level error.

**Tests**

- Check expansion output structurally and check the result with the core type
  checker.
- Compare behavior before and after expansion on bounded examples.
- Reject malformed syntax and an expansion that produces an ill-typed core.
- Exercise a resource limit on recursive expansion or compile-time evaluation.

**Exit criteria**

Met for the bounded two-Boolean module form described above: an Fωμi handler
produces the checked `Exp Bool` result for a user-visible form, and the
compiler-owned parsing, quotation, reference expansion, and checking steps are
listed. This closes only the minimal mechanism experiment; it is not a general
or fully hygienic macro system.

### 3. Implement language capabilities as libraries

**Progress:** The typed `let` builder and expander are ordinary Fωμi terms in `src/core/typed_exp.ml`; `src/core/surface_expansion.ml` provides a restricted host invocation bridge. The CLI invokes it for top-level `let`, `if`, and `when` forms. `if` expands through a Church-encoded `IfSyntax A`; `when` calls that expander with a quoted false default, providing evidence that object-language extensions compose. The dispatcher now accepts host-registered extension callbacks and validates their core/object results; CI registers `choose` as an alias that calls the object-language `if` expander and rejects an inconsistent result. For Boolean-valued top-level `if`/`when` and supported `let`, CLI execution now consumes the object evaluator's result through a checked Church-Boolean decoder. The module-authored `syntax-object` path covers one fixed closed-Boolean signature; other result types use host-lowered core, general module-local dispatch remains open, and nested expansion is limited to the recursively compiled forms documented below. CI also
typechecks a Church pair and an iso-recursive `Maybe` encoding with `Just`,
`Nothing`, and an object-language eliminator, then executes both pair
projections and both Maybe branches. A recursive `List A` is also encoded with
`μ`, `fold`, and `unfold`; CI checks `nil`, `cons`, and its one-layer
eliminator on empty/nonempty values. These library encodings add no kernel
forms, but do not provide source-level `data` declarations. A `fix`-defined
`List.length` is exercised through bounded weak-head evaluation, with parity
observed using Church Booleans; [`docs/library-list.md`](docs/library-list.md)
states the reduction strategy and limits of that observation. `List.foldList`,
`List.map`, and `List.filter` are defined as library terms over the recursive
list encoding. `List.map` is a recursive library function defined through
`foldList` in the separate
[`list-map-lib.fw`](src/lib/list-map-lib.fw), which imports the List
library. Consumers load that dependency transitively and inspect both mapped
elements. `list-filter-lib.fw` now defines `filter` through `foldList`; its demo
filters a three-element Boolean list using identity, typechecks the resulting
`List Bool`, and executes under bounded weak-head evaluation. A negative filter
client with an ill-typed predicate is rejected by the checked module loader.
This is runtime library composition, not syntax-extension composition.
The separate [`query-lib.fw`](src/lib/query-lib.fw) imports `List.map`,
defines filtering through `foldList`, and exports a query function that
composes predicate selection with projection. Its consumer checks a filtered
and mapped Boolean list through the ordinary `caseList` eliminator; CI bounds
evaluation and asserts the result. This is a small runtime DSL authored as a
module, not a syntax extension.
The first H client merged in PR #137 (`3c11c12`):
[`examples/modules/query-binding-client.fw`](examples/modules/query-binding-client.fw).
It composes the public `pipeline/run` handler with `let-one`, imports the
existing query runtime, uses a module-local `Predicate` alias and polymorphic
`A`/`B` binders, captures the scoped `selected` list, and returns an encoded
`List Bool`. Its malformed predicate companion checks a source-located type
error. The handler uses only the published `typedApplyExp` API; no compiler
source has changed. [`docs/library-query-binding-demo.md`](docs/library-query-binding-demo.md)
records the boundary and commands. Focused checks, full local `make test`, and
both hosted CI workflows passed (push 19m49s; PR 16m23s). The declaration
extension experiment is recorded in
[`docs/declaration-extension-experiment.md`](docs/declaration-extension-experiment.md):
the current expression API cannot return scoped module declarations, and the
minimal missing protocol is specified without adding a host-owned per-type
lowering. PR #137's object-language `pipeline-run-exp` is the bounded
self-hosting experiment: it constructs a typed application over `Exp` through
`typedApplyExp`; the compiler checks it against the explicit core expansion,
and the CLI run observes the encoded List result. This reproduces one
expression-expansion stage, not the parser or module loader. The decision is
to keep those host stages in place until the public declaration/scope protocol
has a design and source-origin contract. H's demo, declaration, and
self-hosting decision gates are complete; the limits are recorded in the
experiment document.
New module demos
[`maybe-lib.fw`](src/lib/maybe-lib.fw) and its `some`/`none` consumers
define the recursive type operator, constructors, and eliminator as checked
declarations and execute each branch through imports. `make test` asserts the
result type and Boolean value. This recursive example still uses the host
module loader's import substitution and is separate from the generated
non-recursive `data` form described below; neither is a user-defined macro.
The module reader accepts `(data Name ((A *)) (Ctor field-type ...) ...)` for
non-recursive parameterized sums, plus recursive declarations with one `*`
parameter and any number of fields marked `(rec A)` for that same parameter.
It emits checked Church aliases for sums and checked μ aliases, constructors,
and one-layer `case<Name>` eliminators for recursive declarations. CI exercises
List's Nil and Cons branches, Tree's two-recursive-field node, and rejects a
recursive marker that names another parameter. This remains host code in
`src/core/module_system.ml`, not user/standard-library extensibility parity. General
indexed recursion, GADT indices, named fields, source pattern matching, and
exhaustiveness checks remain open. See
[`docs/library-data-syntax.md`](docs/library-data-syntax.md).

**Work**

Use small core forms to build convenient features as libraries. Start with
constructs whose desugaring is straightforward, then test features that affect
types and binding.

**Demos**

- `let`, sequencing, and a recursive binding form lowered to lambdas and the
  derived fixpoint combinator.
- Algebraic data declarations such as `Maybe A` and `List A`, with constructors
  and eliminators compiled to the available recursive/type-operator core.
- A GADT-like expression declaration and its typed eliminator. For example,
  an `Expr A` may have integer and boolean literals at distinct indices and an
  addition constructor restricted to integer expressions. Measure whether
  constructors, equality evidence, and pattern matching can all be supplied by
  an ordinary library without a privileged compiler path.
- Pattern matching lowered to eliminators; include exhaustiveness and
  unreachable-clause diagnostics if the surface library can support them.
- A user-defined domain-specific language (for example, a small query or
  parser-combinator DSL) implemented in a library and sharing the same core.
- A type-preserving optimizer or specialization pass over `Exp A`.

**Tests**

- Compare each library form with its explicit core expansion.
- Check that constructors/eliminators have the intended types and preserve
  behavior through their encoding.
- Test macro composition, lexical scope, nested expansion, and error spans.
- Use differential tests between surface execution and expanded-core
  execution.
- For optimizers, test type preservation separately from semantic preservation;
  use a stated equivalence relation and bounded evaluation where needed.

**Exit criteria**

Several features that are usually treated as language primitives are supplied
by libraries, and a new DSL can be added without changing the compiler core.
For every demo, record whether it uses a host-only hook; those hooks count
against extensibility parity even when the emitted core is well typed.

### 4. Add typed language extensions

**Progress:** `Calculus.check` now checks term lambdas, type lambdas, and fold
introductions against an expected type, while `type_of` remains the inference
entry point. `tests/elaboration_test.ml` checks positive examples for all three
introduction forms and rejects forged result types, incompatible lambda/type
lambda bodies, and a malformed fold payload. This establishes a small checked
boundary primitive. Registered surface-extension callbacks now receive an
optional expected result type; `compile_closed ~expected_type` checks expanded
and ordinary core terms with the trusted checker, and CI rejects a `choose`
expansion when given an incompatible expected type. Expected types now
propagate through application arguments and both branches of `if`; CI checks a
nested `choose` under a function-domain expectation and rejects a mismatch.
The restricted `let` bridge also passes its annotation to an extension in the
rhs and a bound function's domain to an extension argument. CI exercises both.
General binder/module contexts, existential packaging, and user-authored
elaborators remain open. The indexed `Expr`
library experiment also defines
`Expr Nat` and `Expr Bool` constructors using Leibniz equality witnesses; its
eliminator transports values to the requested index. Its recursive `Add` case
accepts two `Expr Nat` children and carries evidence that the enclosing index is
`Nat`. CI evaluates Boolean literals and checks odd/even addition parity, while
rejecting an integer literal declared at `Expr Bool` and a Boolean child passed
to `Add`. This is a useful
GADT-like library encoding, but it has no indexed `data` syntax, general
constructor declaration mechanism, or pattern matching form. A restricted
non-recursive parameterized `data` sugar generates checked Church aliases and
constructors in the host loader; it is not library syntax or a GADT. The object-language
`typed_apply_exp` also builds an
`Exp B` application from `Exp (A -> B)` and `Exp A`; CI checks its result index,
compares its output to the quoted core application, and rejects an argument at
the wrong type index. This is an initial type-directed extension, not yet a
general extension protocol, existential type packaging API, or type-declaration
facility.

**Work**

- Prototype bidirectional `infer` and `check` interfaces with explicit
  contexts, kinds, errors, and existential packaging.
- Determine how a user extension can introduce type constructors, new
  bindings, and type-directed syntax while returning a core term checked by the
  kernel.
- If libraries need custom typing rules, define a small evidence or elaborated
  core protocol that the kernel can validate. Do not let an extension return
  an unchecked `(term, type)` pair and treat the claim as proof.
- Decide which declarations are compile-time macros and which extend the
  language's type environment. Investigate whether type declarations should be
  elaborated before term declarations.

**Demos and tests**

- A library form that checks an argument against an expected type.
- A library-defined typed `data` declaration expanded into the core's type and
  term constructors.
- Reject a deliberately forged elaboration with a type mismatch.
- Verify expected-type propagation through nested macros and report a
  meaningful source-level error.
- Confirm inference packages a type discovered during elaboration without
  leaking an unsafe cast into the kernel.

**Exit criteria**

The project can state exactly which components are trusted and demonstrate that
library extensions cannot make an ill-typed core program pass the checker.

### 5. Generalize into a surface and module system

**Progress:** The CLI can load `(module ...)` files containing relative
`import`s, kind-checked type aliases, ordered typed term `def`s, and one final
`main`. It checks each declaration before adding it to scope, rejects
duplicate/forward references, expands earlier values using capture-avoiding
substitution, and detects import cycles. CI exercises imported aliases and
terms, module scope, bound-name shadowing, duplicate type/term names, unknown
names, missing imports, cycles, and a malformed imported module whose parse
error retains the imported path and line/column. Modules now support bounded
syntax templates with explicit fresh-name markers and fixed-signature
`syntax-object` declarations backed by typechecked Fω handlers. The object
handler is invoked on closed Boolean operands and compared against a
host-compiled reference; general type constructors, arbitrary object-language
syntax signatures, macro scopes, and source spans for expansions remain open.
The small indexed `Expr A` literal library is documented in
[`docs/library-indexed-expr.md`](docs/library-indexed-expr.md). A separate
`list-map-lib.fw` module imports `list-lib.fw`, defines `map` through its
`foldList`, and is imported transitively by two consumers. This demonstrates
composition of ordinary term libraries through host substitution, not
user-defined syntax extensions or the planned full module/macro system.
Import merging now deduplicates identical declarations when separately
imported modules share the same source dependency, while same-name declarations
from different source modules remain errors. `query-lib.fw` imports both map
and filter libraries, which share `list-lib.fw`, and composes them in an
ordinary typed query function. CI checks that diamond import and rejects a
conflicting declaration from a different source file. Modules can also declare
and import one-rule first-order syntax templates; CI checks an imported
`unless` rewrite that invokes the object-language `if` expander, plus a bad
arity diagnostic and a self-recursive rule. PR #110 routes template rewrite
steps through a phase-specific counter owned by the compilation session and
controlled by `--expansion-fuel`; root and imported recursive-template
regressions check that the allowance cannot reset. Exhaustion reports the phase
and unit count. CI checks success at one template step and exhaustion at 12
steps for both recursive local and imported templates. Generated node size,
import parsing, checking and normalization remain unaccounted; see
[`docs/resource-accounting.md`](docs/resource-accounting.md).
PR #111 replaces hard-coded argv permutations with composable options and adds
stable JSON check/run/error records. The follow-up `--emit-core` command now
serializes checked generated terms to parser-compatible core S-expressions,
including JSON `core` records; CLI regressions reparse identity, fixpoint,
Typecase, fold/unfold, and object-syntax module outputs with the normal checker.
This closes the parseable core-emission subdeliverable but not #68's broader
accounting, complete provenance, toolchain pin, or external walkthrough gates.
PR #113 adds per-session `--source-bytes` and `--module-visits` ceilings; the
root and recursively imported modules share them, and byte reads stop at the
limit. Exact-limit and over-limit tests cover direct input and imported bytes.
PR #114 adds a shared `--substitution-fuel` counter for module definitions,
syntax-template substitutions, object-syntax references, and module `main`.
It charges visited surface nodes and core nodes copied into replacements, with
exact-limit and one-under tests derived from a measured module.
PR #115 adds `--generated-nodes` for the final checked term and normalized
result type and `--output-bytes` for the complete successful stdout record.
Both have exact-limit and one-under tests. These are post-compilation
artifact/output limits and do not bound intermediate syntax, peak formatting
memory, parser nesting/node count, or total heap; checker/normalization work is
now partially measured. PR #116 merged session-shared `--checker-fuel` and
`--normalization-fuel` counters, with exact-limit/one-under checks for imported
modules. PR #117 merged the pinned OCaml 5.4.1 external-project walkthrough.
PR #125 extends the shared normalization ledger to type-equality guards on
runtime `fold`/`unfold` reduction in both full and weak-head evaluation,
including generated Exp execution. Its regression gives check enough budget
to pass, then confirms run exhausts the same session ledger at the first
runtime equality visit beyond the limit. Runtime term visits retain their
separate `--fuel` budget. Parser/intermediate syntax and heap limits, full
provenance, and remaining #68 accounting gates still remained at PR #125.
PR #128 adds per-compilation `--parser-nodes` and `--parser-depth` budgets.
The node counter charges tokenizer entries and located/erased syntax nodes
across root and imported modules; the depth cap prevents parser recursion from
growing unbounded on nested or wide lists. Root and imported exhaustion report
stable resource errors with the active source path. PR #131 adds
`--lexical-resolution-nodes`, a compilation-session counter for the name
reservation scan and each output-node rewrite in lexical binder resolution.
Root and imported module expressions share it; exact-limit and one-under
regressions check both a root program and an imported-module program, including
the source recorded on exhaustion. PR #132 adds `--expansion-created-nodes`,
charging the full surface subtree emitted at each template rewrite across
nested/imported expansions; its imported `unless` regression checks exact-limit
success and phase/source-attributed exhaustion. These are output/traversal
node measures, not byte-accurate allocation. Temporary expansion allocations,
total heap, wall time, and complete provenance remain outside the guarantee.
Templates have an explicit fresh-name marker for hygienic
binder introduction when the author marks identifiers; CI checks a
capture-sensitive example. Rule matching and substitution remain host-side,
there is no line/column expansion trace or full macro scope system, and the
feature does not meet the module-extension exit criteria; see
[`docs/module-syntax-templates.md`](docs/module-syntax-templates.md).
Modules can additionally declare `syntax-object` handlers written as Fω terms.
The imported `object-unless-lib.fw` composes `ifExp` with `falseExp`, and the
CLI checks the result against a reference expansion before running the object
Boolean evaluator. CI checks both branches and rejects a forged handler result.
The legacy protocol supports two closed Boolean operands. V1's `(generated-only)`
mode now omits a reference expansion and evaluates the checked typed `Exp`
artifact at the root and nested under `if` for Boolean results. Other result
types remain encoded weak-head Exp observations; the reference-backed path is
still host-lowered.

**Work**

- Move from one term per file to modules containing declarations, imports,
  syntax definitions, and an expression to run.
- Keep the reader uniform (S-expressions are the current candidate) so adding a
  library form does not require changing the reader.
- Add source spans, expansion traces, and errors that point back through
  generated syntax to the macro call site.
- Establish phase boundaries: which declarations execute during expansion,
  which code runs at runtime, which values can cross phases, and what happens
  when compile-time code diverges or exhausts its fuel budget.

**Demos**

- A small module with a type declaration, term declarations, imports, and a
  main expression.
- A library-defined `let` or `let*` form that introduces bindings.
- A macro-generated binder that remains hygienic when a user has a same-named
  local variable.

**Tests**

- Module scope, shadowing, duplicate declarations, and import errors.
- Expansion ordering, recursive macro detection/fuel exhaustion, and source
  location preservation.
- Macro hygiene under nested and open contexts.
- Ensure generated core terms still pass the trusted checker.

**Exit criteria**

Users can author a module and define a syntax extension without editing the
reader or kernel, and errors identify the source construct that caused them.

### 6. Self-host expansion and elaboration

**Work**

- Implement the stable subset of expansion, representation operations, and
  elaboration in the object language itself.
- Keep the OCaml checker/evaluator as the bootstrap seed while cross-checking
  object-language results against it.
- Minimize the host-only interface to reading input, checking/evaluating the
  seed, and invoking the next-stage implementation.

**Demos and tests**

- Compile the same source module with the OCaml and self-hosted elaborators and
  compare their core output or observable behavior.
- Bootstrap the elaborator from its own source at least one stage.
- Mutate a self-hosted elaboration result and ensure the trusted kernel rejects
  it.
- Track which parts remain trusted after each bootstrap stage.

**Exit criteria**

The language can elaborate its own supported surface subset, and the bootstrap
chain is reproducible from a documented seed.

## Cross-cutting test strategy

- Keep examples as executable regression tests. Each demo should state whether
  it tests parsing, kinding, type checking, normalization, evaluation,
  representation, expansion, or a semantic property.
- Separate positive and negative tests. A rejected program should fail for the
  expected reason, not merely return a nonzero code.
- Use golden output only for stable user-facing diagnostics. Prefer structural
  assertions for ASTs, types, and equivalence.
- Add property tests after the relevant operations stabilize: substitution
  composition, alpha-invariance, type preservation, quotation round trips, and
  evaluation compatibility. Use bounded/fuelled evaluation for the calculus
  with `fix`.
- Run `make test` locally and through GitHub Actions on every push and pull
  request. Keep the CI suite fast; put longer metatheory/artifact checks in a
  separate job once they exist.
- For each claimed theorem or invariant, keep a link from the plan to its
  executable demo, automated test, and (when available) proof or paper section.

## Research questions and decision gates

1. **How much of Racket's macro experience survives a typed representation?**
   Test open syntax, binding control, macro composition, and a realistic DSL
   before settling the public API.
2. **Can typed syntax support new binding and type declarations ergonomically?**
   Compare ordinary syntax expansion, `Exp A` transforms, and bidirectional
   elaboration. Do not assume the most expressive layer should be the default.
3. **What counts as “the same program” for correctness?** Distinguish
   syntactic identity, alpha-equivalence, beta-equivalence, type preservation,
   and runtime semantic preservation. Typed self-representation does not by
   itself prove a transform preserves meaning.
4. **What does Brown's result buy us, and what does it not buy us?** The base
   gives a typed, decidable calculus with intensional type functions and
   recursive types. It does not automatically provide an ergonomic macro
   system, unrestricted dynamic type inspection, hygienic surface syntax, or
   termination of programs using `fix`.
5. **Can the initial metalanguage be retired?** OCaml is the selected seed
   because ordinary ADTs and pattern matching make the first checker
   straightforward. Racket remains a useful comparison for reader, syntax
   objects, and macro UX, but relying on its macro machinery in the seed could
   obscure whether our object language can provide the same facilities.
6. **Is the result satisfying to use?** Evaluate not only expressiveness but
   error messages, discoverability, compile-time performance/resource limits,
   library composition, and how much kernel knowledge a library author needs.

## Near-term next actions

1. **Complete.** Compare each `weakHeadV` branch and reduction strategy
   against `WeakHeadNormalForm.fw`; CI now directly checks retention of
   variables, term abstractions, type abstractions, and folds, plus preservation
   of a non-redex application.
2. The §3.5 constructor correspondence is audited in
   `docs/artifact-comparison.md`, including the conversion case and the
   host-checker boundary. CI now checks closed quotations across all seven term
   constructors and higher-kinded abstractions/applications for the `Exp T`
   index and closedness. This bounded regression suite is not a proof of
   Theorem 3.5.1; an independent derivation representation and stronger
   completeness evidence remain open.
3. **Completed for the declared typed-Exp fragment (#66).** The design
   comparison records why general host reification is blocked by higher-order
   abstraction bodies and why `Quotation.unquote` is not an `Exp` inverse.
   Keep generated `Exp` values as typed runtime artifacts and compose
   object-language consumers. The test suite now applies a represented Church
   pair to its ordinary first-projection consumer via `typed_apply_exp`, then
   evaluates the resulting `Exp Bool`. CLI integration passes a generated
   Boolean expression through an open term context and runs reference-free
   Pair and recursive List artifacts through ordinary typed consumers. Root,
   nested-under-`if`, and polymorphic generated-function Boolean examples also
   run without references. A separate root Pair demo reports its encoded
   weak-head Exp observation, without claiming a host Pair decoder. A follow-on
   open-context Pair example sends an operand under a term binder through the
   same generated-only handler and checks the root's typed-Exp result without a
   Pair decoder. A follow-on composes typed application beneath a binder with
   a bound identity function and records the resulting Pair observation; this
   exercises a generated App node in an open context. The CLI now
   keeps `--expansion-fuel` for handler computation and uses `--fuel` for
   generated result evaluation, reporting a structured
   `E_GENERATED_RUNTIME_FUEL` error when that runtime budget is exhausted.
   A source-authored `fixExp` built from typed Exp constructors produces the
   diverging `fix Bool identity` artifact, whose runtime budget exhausts in the
   generated evaluator. A generated-only handler with a wrong Exp result index
   is rejected during module checking with `E_COMPILE`, before artifact
   evaluation; arbitrary semantics encoded by a well-typed Exp remain user
   code, not host-decoded values. The #66 acceptance review in the issue
   records these guarantees and limits. Runtime fold/unfold equality now uses
   the shared normalization ledger; wider compilation-resource gaps remain
   under #68. Generated-only
   `--emit-core` is rejected because
   there is no ordinary core AST. See
   [`docs/generated-execution-design.md`](docs/generated-execution-design.md).
4. **Partial.** The module-authored recursive `Maybe` remains hand-written.
   Host-owned `(data ...)` lowering now generates checked Church encodings
   for non-recursive parameterized sums and restricted recursive data using
   `(rec A)`, with checked μ aliases, constructors, and one-layer eliminators.
   Generalize declarations through library-visible mechanisms, investigate
   indexed declarations, and keep the declaration/import host boundary
   explicit.
5. **Partial.** `Expr A` uses Leibniz equality `forall P. P A -> P B` and a
   library-defined `caseExpr` eliminator; its evaluator transports results
   with `subst`. CI exercises all three branches, rejects ill-indexed
   constructors, and directly calls the eliminator with typed handlers. This
   confirms an eliminator can be library code without new reader/kernel hooks.
   The comparison with Brown's representation witnesses is in
   [`docs/library-indexed-expr.md`](docs/library-indexed-expr.md). Add source
   pattern syntax, exhaustiveness errors, and a broader constructor system
   through the extension protocol rather than treating this experiment as a
   complete GADT facility.
6. **Partial.** Modules can import bounded first-order templates with explicit
   fresh-name markers, and can associate a checked Fω function with a fixed
   two-Boolean `syntax-object` call. The `unless` handler is executed as an
   object-language term and its `Exp Bool` is checked against a host-compiled
   reference expansion. V1 now also accepts `(generated-only)` to execute the
   checked Exp directly for Boolean results and report encoded weak-head Exp
   observations for other result types. Template matching, operand
   parsing/quotation, and binder identity remain host-owned; the legacy API is closed/Bool-only,
   has no source spans or full macro scope model, and is not at parity with
   ordinary library capabilities. Generalize the typed operand protocol and
   remove the reference-template restriction while preserving kernel checks.
7. **Partial.** `query-lib.fw` and `query-demo.fw` compose filtering and mapping
   as an independently authored runtime DSL over the list libraries. This
   demonstrates ordinary library composition, not macro composition. Revisit
   the top-level question after an independently authored syntax DSL composes
   with those libraries and the trusted feature boundary is measurable.
