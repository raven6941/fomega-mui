# Expanding a conditional under a binder

`examples/if-under-lambda.fw` is the first surface macro accepted under a term
binder:

```lisp
(lam (x (forall (C *) (-> C (-> C C))))
  (if x
    (tlam (C *) (lam (yes C) (lam (no C) yes)))
    (tlam (C *) (lam (yes C) (lam (no C) no))))
```

The host bootstrap parses and typechecks the three operands in the context
`x : Bool`. For this initial fragment, it supplies the bound variable as the
`PExp V Bool` argument received by the represented abstraction and quotes the
closed branches as `Exp` values. The object-language `if_pexp` operation
consumes the open representations and builds the conditional body beneath
`make_abs`. The emitted root still has the type `Exp (Bool -> Bool)`.
The bootstrap compares the evaluated result with the quotation of the explicit
core lambda and checks the result type.

CI applies this generated function to both Church Booleans using the
object-language `typed_apply_exp`, then weak-head evaluates and checks the
result. The CLI accepts and typechecks the same example with `--check`.

`examples/when-under-lambda.fw` adds the composed `when` form:

```lisp
(lam (x (forall (C *) (-> C (-> C C)))) (when x x))
```

The object-language `when_pexp` is itself defined by applying the existing
`if_pexp` worker to a quoted false branch. CI checks both inputs through the
generated `Exp (Bool -> Bool)`, which demonstrates this library composition
inside the same open representation.

This is deliberately a narrow typed-context experiment. The source shape is
a lambda with a direct `if` body; operands may be the bound variable or closed
core expressions, and only one term binder is handled. Type binders,
multiple binders, nested extension dispatch, source-span tracking, hygienic
macro introduction, and a user-authored extension API are still open. The
host remains responsible for recognizing this shape and constructing the
quotation bridge.
