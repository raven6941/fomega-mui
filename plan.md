# Research and implementation plan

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
| Kernel minimality | Partial | OCaml Fωμi seed and CI exist; correspondence and completeness against the artifact still need review. |
| Language minimality | Not demonstrated | The reader handles one term; there are no library-defined binding/data/matching forms yet. |
| Extensibility parity | Not demonstrated | No user extension API exists; no standard-library/user parity test exists. |
| Metaprogramming uniformity | Early experiment | A type-indexed `Exp A` fragment and `isAbs` run as Fωμi terms; their test builder is OCaml. |
| Compositionality | Not demonstrated | No independently-authored extensions currently compose. |
| Typed metaprogramming | Partial fragment | Variables/abstraction/application are indexed by object type and abstraction carries equality evidence; the full `Exp A` is outstanding. |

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
`Typecase`, and derived `fix` syntax. It reads one S-expression term per file.
`make test` exercises the identity, Typecase, and fixpoint examples, and GitHub
Actions runs those checks on pushes and pull requests.

This is only the bootstrap seed. The main research contribution has not yet
been reproduced: a typed self-representation, operations on that
representation, and a self-evaluator. The reader also has no module or
declaration system, user-defined macro API, source locations, or self-hosted
elaborator. The published artifact has already been located and inspected;
before adding infrastructure, compare its Fωμi libraries and tests with this
bootstrap and execute a small adapted representation operation in the object
language.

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

The order is deliberately different from a conventional compiler build-out:

1. Verify the seed against the artifact and run a small object-language
   representation operation. Do not spend another milestone growing the
   OCaml-only inspection path.
2. Expose the smallest mechanism for an Fωμi program to participate in an
   expansion or elaboration step. Implement one library-defined form before
   designing a general macro API.
3. Use that mechanism for binding, algebraic data, and pattern matching; then
   test a GADT-like form and typed transformation. Record which features still
   require compiler privileges.
4. Generalize only the demonstrated needs into a surface/module system,
   diagnostics, and public extension API.
5. Self-host supported expansion/elaboration components after their contracts
   have been exercised by ordinary object-language libraries.

The milestone sections below contain experiment details and exit criteria;
this execution order takes precedence where the section numbering suggests a
different sequence.

### 0. Stabilize the OCaml seed

**Work**

- Document the implemented Fωμi syntax and the correspondence to the
  dissertation's grammar and rules.
- Split syntax, parsing, kind checking, normalization/equivalence,
  term-checking, and evaluation into testable modules.
- Add structured parse/type errors and source spans before a larger surface
  language depends on diagnostics.
- Decide and document the evaluator's reduction strategy. The dissertation
  specifies full β-reduction; retain that behavior or make any change explicit.
- Add an evaluation fuel/step limit for demos and compile-time execution so a
  `fix` program cannot hang the CLI or CI indefinitely.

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

**Progress (bootstrap experiment):** The official artifact and dissertation
chapter have been inspected and summarized in
[`docs/research-notes.md`](docs/research-notes.md). The host-side `isAbs`
probe and closed-term nameless quotation round trip are executable and run in
CI. Open-term quotation under a host-checked context is covered. A
type-indexed `Exp A` fragment for variables, abstraction, and application,
including equality evidence and object-language `isAbs`, now typechecks and
executes (`tests/typed_exp_is_abs.ml` builds the terms). The milestone remains
open until the remaining constructors, quotation, and an evaluator are
reproduced or a documented experiment shows which parts cannot be carried over
and why.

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

### 2. Choose the metaprogramming representation

This investigation should not delay object-language execution of the
published representation. Use the artifact's `Exp A` as the baseline; compare
alternative host representations only when a concrete obstacle appears in the
object-language experiment.

**Work**

- Compare a deep, initial, tagged AST with the dissertation's typed
  higher-order representation. The current OCaml AST is an implementation
  representation, not evidence that users can write safe, compositional macros.
- Determine whether `Exp A` supports both closed and open expressions, fresh
  binders, type inspection, and existentially packaged inferred types.
- Keep quotation distinct from arbitrary representation values unless a
  validity theorem shows they coincide. If some values cannot correspond to
  quotations, make the distinction visible in the API.
- Decide which type information is inspectable. `Typecase` inspects the
  structure of types during type-level normalization; that alone does not
  provide a dynamic run-time type representation or dynamic type checker.

**Demos and tests**

- Quote open identity/application terms under an explicit typed context.
- Rename a bound variable and verify free variables remain unchanged.
- Compose two type-preserving transformations and check their result type.
- Attempt malformed and non-quotation representations; reject or classify
  them according to the proven API contract.
- Compare quotation round-trip, beta-equivalence, and evaluator correctness as
  separate properties.

**Exit criteria**

The project has a chosen representation with documented binding behavior,
quotability conditions, and theorems or executable properties for its core
operations.

### 3. Build a minimal surface and module system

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

### 4. Implement language capabilities as libraries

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

### 5. Extend elaboration without trusting arbitrary claims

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

1. Record an artifact-to-bootstrap comparison, including what the original
   artifact already provides and what its library syntax needs from a reader.
2. Extend the object-language `Exp A` subset with type abstraction/application
   and quantified-type witnesses, then run a paper-aligned `isAbs` example.
3. Prototype the smallest object-language macro/expansion invocation and write
   one library-defined binding form; defer general module machinery.
4. Implement a GADT-like data declaration and typed pattern-matching demo, and
   count the remaining privileged compiler features.
5. Revisit the top-level question after an independently authored DSL composes
   with those libraries and the trusted feature boundary is measurable.
