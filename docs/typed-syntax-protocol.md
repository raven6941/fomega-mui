# Typed object syntax protocol: design contract

This document records the versioned path for roadmap issue [#67](https://github.com/raven6941/fomega-mui/issues/67). `syntax-object/v1` is implemented for explicitly checked type/expression operands and one scoped binding operand. The checked representation seed is imported explicitly as `builtin:typed-exp/v1`; remaining bootstrap limits are listed below.

## Design constraints

* **Explicit checking first.** A declaration names operand and result types. The compiler checks the handler against the derived Fωμi type and checks every invocation in its lexical context. Existential result-type inference is a separate extension.
* **One protocol.** Standard forms and user forms are registered through the same descriptor interpreter. There must be no form-name or arity-specific handler branch in the host.
* **Bindings are scoped values.** A binding operand is compiled under a fresh, typed term variable and packaged as `Exp (A -> B)`. Its represented function closes over the introduced binder while retaining any typed caller-context representation it captures. The handler receives no source string or unchecked body.
* **Type arguments are kinds, not runtime syntax.** A type descriptor binds a type variable at its stated kind. Handler types are universally quantified over those variables; a call instantiates the handler with the caller's resolved type argument before applying term operands.
* **The kernel remains the trust boundary.** The handler's result must have the declared `Exp R` type, its decoded core must typecheck at `R`, and the existing agreement check remains in force wherever a reference expansion is supplied. No handler can assert a type for unchecked core.

## Version 1 protocol shape

```lisp
(syntax-object/v1 identity-function
  (identity-function $function)
  ((expr $function : (-> Bool Bool)))
  (-> Bool Bool)
  keep-function
  $function)
```

The implemented `syntax-object/v1` subset accepts leading kinded `type`
descriptors, followed by an ordered list of explicitly typed `expr`
descriptors and an explicit result type. Expression operands are elaborated in
the invocation's active term and kind contexts, including references to
surrounding binders. Type arguments are resolved in that same kind context and
checked before the handler is instantiated. Its handler signature for the
example below is:

```text
Exp (Bool -> Bool) -> Exp (Bool -> Bool)
```

`bind` descriptors may occur once in the current executable subset. For
example, [`object-let-binding-lib.fw`](../examples/modules/object-let-binding-lib.fw)
declares a library-defined binding form:

```lisp
(syntax-object/v1 let-one
  (let-one $A $B $rhs $name $body)
  ((type $A : *)
   (type $B : *)
   (expr $rhs : A)
   (bind $name $body : A => B))
  B
  let-one-exp
  (let ($name A $rhs) $body))
```

The handler type is derived as
`forall A. forall B. Exp A -> Exp (A -> B) -> Exp B`. The binding identifier
is freshened by the lexical resolver; the body is checked as a function under
the caller's current term/type contexts. Multiple bind descriptors per syntax
declaration are not supported yet. The parser rejects duplicate or mismatched
placeholders, unsupported kinds, and malformed descriptors before registering
a handler.

## Invocation algorithm

1. Match the syntax head and descriptor arity; bind call-site operands to placeholders without textual substitution into core terms.
2. Parse type arguments, resolve module aliases and lexical type variables, check their kinds in the active kind context, and instantiate the handler's leading `forall`s.
3. Elaborate expression operands at their declared types in the invocation's active kind and term contexts, preserving their typed open `PExp` representation.
4. For each binding operand, resolve a fresh binder, elaborate the body at its declared codomain under that binder and the caller's contexts, then form a checked lambda at `A -> B` and package it as `Exp (A -> B)`.
5. Apply the object-language handler to the typed quotations. Check the returned representation against `Exp R`, obtain/check its core result at `R`, and compare it with an optional independently authored reference expansion under the normal fuel bound.
6. Continue elaboration with the checked core result and the caller's expected type.

Type substitutions apply to the declaration's reference template before
call-site expression operands are inserted. This prevents a descriptor
parameter such as `A` from capturing a caller's distinct type variable also
spelled `A`. Quotation comparison treats type indices modulo the calculus'
type β-equivalence, which is needed for aliases encoded as type-level lambdas.

The implementation reuses the regular contextual elaborator for both standard and user handlers. Binding operands work beneath term and type binders; type aliases and imports resolve through the same descriptor path for every author. The compiler-supplied `builtin:typed-exp/v1` publishes checked `PExpF`, `PExp`, and witness type aliases, plus the representation constructors, `matchExp`, `typedApplyExp`, `identityExp`, `isAbsExp`, and `sizeExp`. See [`object-language-syntax-modules.md`](object-language-syntax-modules.md) for the author-facing API and seed boundary.

## Explicit limits and proof obligations

Version 1 starts in check mode: each expression and result type is declared.
The current executable subset accepts contextual expression operands, type
arguments, and one scoped binding descriptor per syntax declaration.
Existential result packages are not yet implemented. The compiler still uses the declared reference
expansion to produce the core program and checks the generated object
representation against that result at the enclosing compilation boundary. It
does not introduce new type constructors or claim semantic preservation from
type preservation alone. A reference expansion is a test oracle, not a proof
for arbitrary handler programs; removal of that oracle requires an explicit
trusted contract and new parity evidence.

The final reference slot may instead be `(generated-only)`. This makes the
typed `Exp` result authoritative: its index is checked and the CLI evaluates
it through the object-language weak-head evaluator. Church `Bool` results use
the checked Boolean observer. Other result types are returned as encoded
weak-head `Exp` observations, not host runtime values, and `--emit-core` is
rejected because no ordinary core AST was produced. This is an initial
generated-only slice; see [`generated-execution-design.md`](generated-execution-design.md)
for its limits.

CI includes two independently imported object-language libraries (`let-one` and polymorphic `unless`) composed in both nesting orders beneath term and type binders, with a polymorphic function result and separate List and Pair result checks. A collision client binds `let-one-exp` and `unless-exp` in the caller's scope while using both libraries. Paired ill-typed standard/user clients require identical caller-context type errors after source paths are removed. CI also defines `let`, `if`, and `when` as `syntax-object/v1` declarations in `standard-object-syntax.fw`; a CI invocation disables their compiler-owned adapters and evaluates a nested composition through the shared contextual registry and object-language Boolean evaluator. The descriptor/caller type-name collision and type-level-encoded result types are regressions. The reference expansion remains a host-checked oracle. The descriptor parser, lexical binder identity creation, and typed representation seed are still bootstrap mechanisms; gradual source-authored migration and the remaining trusted-boundary design are outstanding.

## Implementation sequence

1. Land this contract and generic explicitly typed expression operands/results.
2. Add type-argument descriptors and kind-checked instantiation.
3. Elaborate expression and type arguments in caller contexts.
4. Add one scoped binding descriptor using the same contextual elaborator; `let-one` now exercises its typed handler path.
5. Migrate standard `let`, `if`, and `when` through the shared public registration path; test against old adapters before deleting them.
6. Complete the acceptance matrix above, update the trust-boundary guide, then close #67 only when all gates pass.
