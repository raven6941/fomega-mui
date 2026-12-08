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
| Representation | `fomega/lib/Repr.fw` defines `PExpF`, `PExp`, and `Exp`; constructors carry type equality and quantified-type witnesses | A type-indexed `Exp A` fragment for variables, abstraction, and application runs in the object language with a PHOAS-style variable family and equality witness. Type abstraction/application and fold/unfold cases remain. |
| Structural predicate | `fomega/lib/IsAbs.fw` defines a fold whose abstraction cases return true | A typed object-language `isAbs` distinguishes abstraction, application, and variable cases; `metaprogram.ml` remains a host AST baseline. |
| Self-evaluation | Object-language libraries include weak-head and normalization-by-evaluation implementations | No object-language evaluator over represented terms |
| Program organization | Artifact library uses declarations and `load` statements, with dedicated Fωμi file tests | One core term per file; no declarations, imports, or library loader |
| Regressions | Separate typecheck, equivalence, and normalization test suites | CI exercises core examples, host quotation round trips, and the type-indexed object-language `isAbs` fragment |

## Consequence for implementation order

The bootstrap and the artifact overlap on the core calculus, but the artifact
already contains most of the representation operation the project needs to
reproduce. More OCaml-only representation machinery would duplicate that
result without answering whether Fωμi programs can use it. The current
type-indexed fragment is in `tests/typed_exp_is_abs.ml`: it constructs
`PExpF`/`PExp`/`Exp A` for variables, abstractions, and applications, includes
an explicit equality encoding in the abstraction case, and builds `isAbs` as
an Fωμi term. The bootstrap checks those terms and evaluates the predicate on
closed representations at several types. The OCaml test is an AST builder;
the represented values and `isAbs` run in the object calculus.

This ports a subset of Brown's type-indexed `Exp A`, not the full
representation: type abstraction/application, recursive term constructors,
quotation, and the paper's quantified-type witnesses are still missing. The
full `Repr.fw` library is not a drop-in input: it uses named declarations,
`load`, equality helpers, quantified-type witnesses, and object-language
fold/unfold constructors, while this bootstrap accepts one S-expression term.
The port should remain clearly scoped and should now expand toward the
artifact's exact remaining constructors, quotation, and evaluator.
