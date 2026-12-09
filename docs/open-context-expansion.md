# Expanding a conditional under a binder

`examples/if-under-lambda.fw` is the first surface macro accepted under a term
binder:

```lisp
(lam (x (forall (C *) (-> C (-> C C))))
  (if x
    (app (lam (y (forall (C *) (-> C (-> C C)))) x) x)
    (tlam (C *) (lam (yes C) (lam (no C) no))))
```

The host bootstrap parses and typechecks the three operands in the context
`x : Bool`. The checked quotation traversal recursively constructs `PExp V`
nodes for arbitrary core operands in that context, including nested term
abstractions; occurrences of `x` map to the represented variable supplied to
the outer `make_abs` callback. The object-language `if_pexp` operation consumes
those open representations and builds the conditional body. The emitted root
still has the type `Exp (Bool -> Bool)`.
The bootstrap compares the evaluated result with the quotation of the explicit
core lambda and checks the result type.

CI applies this generated function to both Church Booleans using the
object-language `typed_apply_exp`, then weak-head evaluates and checks the
result. The CLI accepts and typechecks the same example with `--check`.

`examples/when-under-lambda.fw` adds the composed `when` form:

```lisp
(lam (x (forall (C *) (-> C (-> C C))))
  (when x (app (lam (y (forall (C *) (-> C (-> C C)))) x) x)))
```

The object-language `when_pexp` is itself defined by applying the existing
`if_pexp` worker to a quoted false branch. CI checks both inputs through the
generated `Exp (Bool -> Bool)`, which demonstrates this library composition
inside the same open representation.

This is deliberately a narrow typed-context experiment. The source shape is
a lambda with a direct `if` or `when` body and one outer term binder; its
operands can be arbitrary core terms checked in that context. Type binders,
multiple binders, nested extension dispatch, source-span tracking, hygienic
macro introduction, and a user-authored extension API are still open. The
host remains responsible for recognizing this shape and constructing the
quotation bridge.
