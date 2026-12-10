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
values and their quotations, `ifExp`, and the typed `letExp` application
builder. It is compiler-supplied but explicit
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

The versioned `syntax-object/v1` protocol additionally accepts
`(generated-only)` in place of its reference template. Its checked `Exp` is
then the authoritative reported artifact. The CLI runs generated Boolean
results through the object evaluator, including a polymorphic generated
function applied beneath an enclosing application. For other result types it
reports the encoded weak-head `Exp` observation; no general host runtime
decoder is claimed. The generated-only path rejects `--emit-core`.

## Versioned representation API

Ordinary handler modules can opt into `builtin:typed-exp/v1`. It includes the
Boolean/`Exp` seed above and publishes checked aliases for `PExpF`, `PExp`,
`Eq`, `IsAll`, `StripAll`, `UnderAll`, and `Inst`. Its checked terms include
`reflExp`, `varNode`, `absNode`, `appNode`, `tabsNode`, `tappNode`,
`foldNode`, `unfoldNode`, `matchExp`, `typedApplyExp`, `identityExp`,
`isAbsExp`, and `sizeExp`. The constructors expose their equality and
quantified-type witness arguments in their Fωμi types; they do not accept
unchecked syntax. The existing typed-object descriptor operations supply
caller-context expressions, type arguments, and one scoped binding operand.

[`typed-exp-v1-api.fw`](../examples/modules/typed-exp-v1-api.fw) imports the
versioned API and constructs the typed representation of a polymorphic
identity function. Importing the prelude typechecks each exported term before
it is available to the module.

This is a compiler-supplied seed library, not yet a source-authored `.fw`
library. Terms are generated from the OCaml `Typed_exp` definitions and
checked on import; gradual migration to checked source generation remains a
separate issue #67 gate. The API exposes witness *types* and constructors
which accept witnesses; some type-specific `StripAll`/`UnderAll`/`Inst`
witness values are still constructed by the trusted quotation/context bridge.
Descriptor parsing, lexical binder identity creation, reference expansion for
reference-backed v1 forms, and the enclosing agreement check are also
bootstrap responsibilities.

## Explicitly typed operands

`syntax-object/v1` introduces a shared, check-mode registration path for a
declared list of expression operands and a declared result type:

```lisp
(syntax-object/v1 identity-function
  (identity-function $function)
  ((expr $function : (-> Bool Bool)))
  (-> Bool Bool)
  keep-function
  $function)
```

The compiler derives the handler type from the descriptors; here it checks
`Exp (Bool -> Bool) -> Exp (Bool -> Bool)`. At invocation it
checks each operand at the declared type in the current caller context, applies
the handler to its typed representation, and checks the reference expansion at the declared
result type. `typed-object-function.fw` demonstrates a function operand with
a module-defined `Bool` type alias and `bad-typed-object-function.fw` verifies
rejection of a value at a different type. Type arguments can be declared
before expression descriptors, resolved through module aliases, kind-checked,
and used to instantiate the handler's universal type:

```lisp
(syntax-object/v1 typed-identity
  (typed-identity $A $expression)
  ((type $A : *) (expr $expression : A))
  A
  identity-exp
  $expression)
```

`typed-object-type-argument.fw` applies this form at `Bool`; the negative
`bad-typed-object-kind.fw` passes a type operator where `*` is required and
checks the kind error. Type arguments and expression operands are elaborated
in caller contexts.

## A library-defined binding form

`object-let-binding-lib.fw` uses one `bind` descriptor to define `let-one`.
The resolver gives the introduced name a fresh lexical identity; the handler
receives the checked body as `Exp (A -> B)`. Its explicit reference expansion
uses the ordinary contextual `let` route. The consumer demo invokes it beneath
both a type binder and an outer term binder, deliberately reusing `outer` as
the introduced name to test shadowing. Negative examples reject an ill-typed
body and a non-identifier binding target.

The current protocol allows one scoped binding descriptor per declaration.
[`standard-object-syntax.fw`](../examples/modules/standard-object-syntax.fw)
defines `let`, `if`, and `when` with `syntax-object/v1` and the same registry
used by imported user extensions. Its explicit forms are `(let A B rhs name
body)`, `(if A condition yes no)`, and `(when condition body)`: annotations
make the prototype's typed operands precise. `--no-legacy-forms` disables the
compiler-owned forms and CI executes a nested standard-library demo, including
its typed reference expansion and Boolean result through the object evaluator.
The paired caller-context type errors are also compared in CI after removing
source locations. Ordinary unannotated surface forms remain a convenience
adapter. This demonstrates a common registration, checking, expansion, and
execution path. The legacy
`syntax-object` form still uses its fixed Boolean descriptor list.

## Independently imported v1 extensions

[`object-unless-v1-lib.fw`](../examples/modules/object-unless-v1-lib.fw)
defines a typed, polymorphic `unless` through `ifExp`; it is separate from the
legacy `object-unless-lib.fw`. The two clients import `let-one` and v1
`unless` in opposite orders and compose them in both nesting directions under
a term binder and a type binder. The descriptor's `A` is deliberately
instantiated with the caller's own type variable also named `A`, exercising
the separation between descriptor substitution and caller operands.

Separate clients check `let-one` at Church-encoded List and Pair result types.
These cases exposed two bridge requirements now covered in CI: substitute
descriptor type variables in the reference template before inserting caller
operands, and compare quoted type indices up to Fωμi type β-equivalence.
These examples cover cross-import composition. The standard forms have a
separate disabled-adapter parity demo; that does not yet complete #67's
remaining source-migration and trusted-boundary cases. The cross-import
clients now include polymorphic function results and a caller-scope collision
with the definition-site helpers `let-one-exp` and `unless-exp`.
