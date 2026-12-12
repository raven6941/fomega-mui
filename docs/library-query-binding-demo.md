# Query pipeline with a library binding

This client composes two independently authored `syntax-object/v1` libraries
with the existing `List`, `filter`, `map`, and `query` modules:

- [`query-pipeline-syntax-lib.fw`](../examples/modules/query-pipeline-syntax-lib.fw)
  defines `pipeline/run`. Its Fωμi handler uses the published
  `typedApplyExp` operation to apply a typed pipeline to a typed source.
- [`object-let-binding-lib.fw`](../examples/modules/object-let-binding-lib.fw)
  defines the scoped `let-one` binding form.
- [`query-binding-client.fw`](../examples/modules/query-binding-client.fw)
  imports both libraries and the existing query runtime.

The client declares a module-local `Predicate A` type alias. Its
`run-query` definition is polymorphic in both `A` and `B`. In `main`, `let-one`
binds a Church-encoded `List Bool` as `selected`; the nested `pipeline/run`
invocation captures that fresh binding as its source expression. The resulting
program has type `List Bool`, a non-Boolean result. Weak-head execution retains
both Boolean elements, demonstrating that the composed filter/map pipeline
runs through the libraries.

The malformed companion
[`query-binding-bad-predicate.fw`](../examples/modules/query-binding-bad-predicate.fw)
passes a Boolean where the query function expects a predicate. CI checks that
compilation rejects it at the source call site.

The demo changes no compiler code. `list-lib.fw` now imports the same built-in
Bool definition used by the typed representation API, so the query libraries
and object-syntax seed share one type identity when imported together. This is
an ordinary library dependency alignment; the checker, evaluator, syntax
protocol, and host lowering are unchanged.

Run it with:

```sh
./bootstrap --check examples/modules/query-binding-client.fw
./bootstrap --weak-head --fuel 100000 examples/modules/query-binding-client.fw
```

The weak-head printer exposes the Church-encoded list and its elements. There
is no general host decoder or pretty-printer for arbitrary library data yet.
