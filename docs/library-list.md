# Recursive `List` library

`examples/modules/list-lib.fw` defines a recursive `List A` type operator,
`nil`, `cons`, a one-layer `caseList` eliminator, `foldList`, Church numerals,
and `length`. The recursive `foldList` uses the derived `fix` term, and
`length` is expressed through the fold. These are ordinary checked Fωμi module
definitions over `μ`, `fold`, and `unfold`.

The consumer programs use `length` as an iterator over Church Booleans, with
Boolean negation as the step function and `false` as the initial value. This
observes length parity: the one-element case returns `true`, and the two-element
case returns `false`. The demo reports parity rather than printing a native
integer, since the core has no primitive numeric type.

`examples/modules/list-map-lib.fw` imports `list-lib.fw` and defines `map` by
composing `foldList` with `cons` and `nil`. The `list-map-first.fw` and
`list-map-second.fw` consumers import `list-map-lib.fw` transitively, map
Boolean negation over a two-element list, and inspect the head and tail. They
check that `map` processes the tail and preserves element order. This is
composition of runtime term libraries through the host module loader; it does
not establish composition of syntax extensions.

The bootstrap's default full β-reducer visits lambda bodies and diverges on
some recursive definitions even when a weak-head observer would terminate.
`--weak-head --fuel STEPS FILE` provides a bounded, explicit weak-head strategy
for these programs. The four length and map consumers run with a budget of
100000 evaluator node visits; CI checks their result types and selected Boolean
values.

This is library-level recursion and an observation demo, not source `data`
syntax, a generated pattern matcher, or a claim that arbitrary recursive
programs terminate.


`examples/modules/list-filter-lib.fw` imports the shared fold library and defines
`filter` as an ordinary term. Its step applies a predicate and uses the Church
Boolean to choose between prepending the current element and retaining the
accumulator unchanged. `list-filter-demo.fw` runs this over
`[true; false; true]` with the identity predicate. CI typechecks the consumer and
runs it using fuel-bounded weak-head evaluation. A negative module supplies an
ill-typed predicate and CI confirms the checked loader rejects it. The demo
currently returns the recursive list representation rather than printing
host-language values.
