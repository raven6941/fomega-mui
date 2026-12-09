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
