# Fωμi exploratory language

This is an OCaml bootstrap implementation of the core calculus from Matt
Brown's 2017 dissertation, *Typed Self-Applicable Meta-Programming*. The goal is
to explore a small typed core whose typed self-representations can eventually
support user-defined language features.

The implementation uses ordinary, tagged OCaml algebraic data types for kinds,
types, and terms. The object-language kind checker and type checker are explicit;
the host type system does not decide whether object-language terms are valid.

## Current core

The checker and evaluator implement:

- System Fω kinds, polymorphic terms, type operators, and type-level β-reduction.
- Iso-recursive types `μ F A` and term forms `fold F A e` / `unfold F A e`.
- The intensional `Typecase` type operator for arrow, universal, and recursive
  types, including its quantified-type capture side condition.
- The paper's derived `fix` combinator, accepted as source sugar and expanded
  into `fold` and `unfold` terms. `fix` is not a primitive calculus construct.

The core reader accepts one S-expression term per file. Examples:

```sh
export PATH=/workspace/.local/bin:$PATH
make
./bootstrap examples/identity.fw
./bootstrap examples/typecase.fw
./bootstrap --check examples/fixpoint.fw
```

Evaluation uses full β-reduction and therefore may not terminate for programs
using `fix`. `--check` checks a program without evaluating it. Use
`--fuel STEPS FILE` to bound full evaluation. The budget counts visited term
nodes, including work after substitution, and reports a fuel error when it
reaches zero. For example:

```sh
./bootstrap --fuel 50 examples/fixpoint.fw
```

OCaml 5.4.1 is installed under `/workspace/.local`.

## Next research steps

The current executable is the OCaml seed, not yet the complete language vision.
The next milestones are to reproduce the dissertation's typed self-
representation and self-evaluator, add raw surface syntax and library-defined
elaboration, and then move the checker and elaborator into the object language.
Open syntax, dynamic packaging of inferred types, and the boundary between
type-preserving transforms and meaning-preserving transforms remain design
questions for that later layer.

See [plan.md](plan.md) for the full research question, architecture options,
implementation milestones, demos, regression tests, and decision gates.
See [docs/research-notes.md](docs/research-notes.md) for the first artifact
inspection and runnable representation-operation experiments. Try
`./bootstrap --quote-roundtrip examples/roundtrip-binders.fw` to see the
nameless binder round trip.
`make test` also checks and evaluates a type-indexed object-language `Exp A`
representation and `isAbs` over term and type abstractions/applications; see
[tests/typed_exp_is_abs.ml](tests/typed_exp_is_abs.ml). It covers all seven
`PExpF` cases, including fold and unfold, and checks a host-side quotation
bridge that emits `Exp A` for closed core terms. It also checks a
Church-encoded `LetSyntax A B` constructor and an Fωμi expander that lowers its
typed rhs and continuation to application of an abstraction. The test invokes
it through a restricted parsed `let` bridge. The host currently recognizes
returning the bound value, applying a bound function to a closed argument,
using it under a new lambda, and shadowing the let name in that lambda; it
still creates the typed continuation, and raw surface syntax is not yet an
object-language datatype.
