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

`examples/nested-open-if.fw` and `examples/nested-open-when.fw` extend the
bridge to multiple nested term binders and recursively nested extensions. The
`if` demo puts a conditional inside a lambda passed as an application operand;
the `when` demo composes `when` with a nested `if` under two lambdas. CI applies
the generated functions with `typed_apply_exp` and checks the Boolean results.
The same open compiler handles surface forms in function and argument
positions of applications.

`examples/nested-open-let.fw` tests a library binding inside the same open
context. Its `let_pexp` worker applies the represented abstraction to the
represented rhs; the continuation receives a PExp binder, and its body composes
`when` with `if`. CI checks both inputs through the generated function.

`examples/type-binder-open-if.fw` puts the same object-language conditional
inside a type abstraction and branches between identity functions at the bound
type. This exercises the `TAbs` representation case and carries a kind context
while checking the source body. Arbitrary core forms mentioning a bound type
variable still need a kind-context-aware quotation traversal.

This remains a bootstrap bridge rather than an extension API: the host
recognizes `if`/`when`, builds typed quotations, and invokes the object-language
workers. Nested term and type lambdas and applications are supported; other
surface extensions under binders, source-span tracking, hygienic macro
introduction, and user-authored syntax modules remain open.
