# Recursive `List` library

`examples/modules/list-lib.fw` defines a recursive `List A` type operator,
`nil`, `cons`, a one-layer `caseList` eliminator, Church numerals, and recursive
`length` and `map` functions using the derived `fix` term. The declarations are
ordinary checked Fωμi module definitions over `μ`, `fold`, and `unfold`.

The consumer programs use `length` as an iterator over Church Booleans, with
Boolean negation as the step function and `false` as the initial value. This
observes length parity: the one-element case returns `true`, and the two-element
case returns `false`. The demo reports parity rather than printing a native
integer, since the core has no primitive numeric type.

`list-map-first.fw` and `list-map-second.fw` map Boolean negation over a
two-element list and inspect the head and tail. They check that `map` recurses
through the tail and that the transformed values retain their order.

The bootstrap's default full β-reducer visits lambda bodies and diverges on
some recursive definitions even when a weak-head observer would terminate.
`--weak-head --fuel STEPS FILE` provides a bounded, explicit weak-head strategy
for these programs. The four length and map consumers run with a budget of
100000 evaluator node visits; CI checks their result types and selected Boolean
values.

This is library-level recursion and an observation demo, not source `data`
syntax, a generated pattern matcher, or a claim that arbitrary recursive
programs terminate.
