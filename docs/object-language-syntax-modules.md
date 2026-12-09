# Module-authored object-language syntax

Modules can opt into the first Fωμi-authored syntax-handler path by importing
the compiler-supplied object representation library:

```lisp
(module
  (import "builtin:typed-exp")
  (def expand-unless
    (-> (tapp Exp Bool) (-> (tapp Exp Bool) (tapp Exp Bool)))
    (lam (condition (tapp Exp Bool))
      (lam (body (tapp Exp Bool))
        (app
          (app
            (app (tapp ifExp Bool) condition)
            falseExp)
          body))))
  (syntax-object unless
    (unless $condition $body)
    expand-unless
    (if $condition false $body))
)
```

`syntax-object` takes a pattern, an ordered `(args ...)` list of proper input
types, a proper result type, a handler name, and a reference surface
expansion. The pattern must have one distinct `$placeholder` per input type.
For example, `(args Bool Bool) Bool` requires a handler of type
`(Exp Bool) -> (Exp Bool) -> (Exp Bool)`. At a call, the bridge compiles each
closed operand against its declared input type, quotes it as `Exp A`, and
applies the object-language handler. The bridge compiles the reference against
the declared result type and requires the handler's `Exp B` to equal the
checked quotation of that core term. For Boolean results, the CLI then runs the
object-language evaluator and checked Boolean decoder. For other result types,
the handler output is checked but runtime evaluation still uses the host
reference core.

The `unless` examples exercise both Boolean branches. `object-same-nat.fw`
demonstrates an object-language identity expander over Church `Nat`, while
`bad-object-unless.fw` returns a forged Boolean constant and is rejected at the
object/core agreement check.

`builtin:typed-exp` exposes the `Bool` and `Exp` type aliases, the two Boolean
values and their quotations, and `ifExp`. It is compiler-supplied but explicit
at the import site. The object-language author writes and typechecks the
transformer; the reference expansion remains a host-compiled correctness
witness and is also what the CLI prints as the program form.

This protocol is still narrow. Operand and result types are declared per
syntax form, but types cannot be abstracted over in a handler signature,
arguments must be closed, and a host reference expansion is required. It does
not provide a general `Exp` unquoter, arbitrary syntax-object construction,
open-context module macros, source-span traces, or user/standard-library
parity. The object-language handlers are checked and their Boolean results are
executed by the object evaluator, but other result types still run through the
host reference core.
