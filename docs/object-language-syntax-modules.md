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

`syntax-object` currently accepts exactly two distinct expression
placeholders, and its handler must have type
`(Exp Bool) -> (Exp Bool) -> (Exp Bool)`. The handler is an ordinary module
definition: the trusted checker checks it like other terms. At a call, the
bridge compiles both closed Boolean operands, quotes them as `Exp Bool`, and
applies the object-language handler. The declaration's final expression is a
reference surface expansion. The bridge compiles that reference through the existing `if`
expander and requires the handler's `Exp` result to equal the checked quotation
of the reference core. For Boolean results, the CLI then runs the
object-language evaluator and checked Boolean decoder. The two examples exercise
both `unless` branches; `bad-object-unless.fw` returns a forged constant and is
rejected at the object/core agreement check.

`builtin:typed-exp` exposes the `Bool` and `Exp` type aliases, the two Boolean
values and their quotations, and `ifExp`. It is compiler-supplied but explicit
at the import site. The object-language author writes and typechecks the
transformer; the reference expansion remains a host-compiled correctness
witness and is also what the CLI prints as the program form.

This first protocol is deliberately narrow. It handles two closed `Bool`
arguments and a `Bool` result, requires a reference expansion, and does not
provide a general `Exp` unquoter, arbitrary syntax-object construction,
open-context module macros, source-span traces, or user/standard-library
parity. The underlying object-language `ifExp` and Boolean evaluator provide
the executable metaprogramming path, while those limits keep this from being a
general macro system.
