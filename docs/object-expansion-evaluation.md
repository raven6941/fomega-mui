# Executing generated Boolean expansions

For a top-level `if`, `when`, or supported `let` whose result type is Church
`Bool`, the CLI uses the object-language `weakHead` evaluator on the generated
`Exp Bool`.
The bootstrap then applies a checked, host-side Boolean decoder: it compares
the resulting represented term with the two quotations for `true` and `false`
and returns the corresponding core Boolean value. `--trace-expansion` reports
when this path supplied the runtime result.

This is the first execution slice for generated expansion output. It is not a
general unquoter: the decoder accepts only closed Church Booleans. Other result
types, module expressions, and nested expansion shapes continue through the
host-lowered core path. The term printed before evaluation is also the verified
host lowering, so the trace marker is the evidence that the result came from
the object-language evaluator. Expansion/evaluation fuel bounds this path.

CI exercises both branches for `if` and `when`, plus a `let` returning `true`;
it checks the decoder directly and asserts the CLI trace marker. The host
lowering remains a useful reference for the checked object-language result;
this bounded Boolean case does not establish a general semantic-preservation
theorem.

The CI suite also expands a `let` whose result is a Boolean identity function,
applies that generated `Exp (Bool -> Bool)` with the object-language
`typed_apply_exp`, then evaluates and decodes both Boolean results. This shows
that a generated higher-type representation can be consumed by another typed
object-language operation, even though the CLI still cannot unquote arbitrary
result types.

The follow-up design spike compares a checked reifier with a representation-
preserving typed-consumer API and chooses the latter for general generated
execution. It includes a Church-pair projection composed through
`typed_apply_exp`; see [`generated-execution-design.md`](generated-execution-design.md).

`syntax-object/v1` also accepts `(generated-only)` in place of a reference
template. The CLI reports and evaluates that checked `Exp` artifact. Church
`Bool` results use the existing checked Boolean observer; other results remain
encoded weak-head `Exp` observations. Core emission is rejected in this mode
because the object representation is not an ordinary core AST.
