# Typed object syntax protocol: design contract

This document is the first deliverable for roadmap issue [#67](https://github.com/raven6941/fomega-mui/issues/67). It defines the common path that syntax modules and ordinary user modules must use. The grammar below is a proposed, versioned API; it is not a claim that all forms are implemented yet.

## Design constraints

* **Explicit checking first.** A declaration names operand and result types. The compiler checks the handler against the derived Fωμi type and checks every invocation in its lexical context. Existential result-type inference is a separate extension.
* **One protocol.** Standard forms and user forms are registered through the same descriptor interpreter. There must be no form-name or arity-specific handler branch in the host.
* **Bindings are scoped values.** A binding operand is compiled under a fresh, typed term variable and packaged as a closed representation of a function. The handler receives `Exp (A -> B)`, not a source string or a body compiled with an unbound name. This keeps capture avoidance in the existing core substitution/quotation machinery.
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

`bind` descriptors remain a design target, not implemented syntax. The eventual
binding form will match one body operand, check it under the declared fresh
term variable, and present it to the handler as a represented function. Its
handler signature will be derived mechanically. The parser rejects duplicate
or mismatched placeholders, unsupported kinds, and malformed or conflicting
expression descriptors before registering a handler.

## Invocation algorithm

1. Match the syntax head and descriptor arity; bind call-site operands to placeholders without textual substitution into core terms.
2. Parse type arguments, resolve module aliases and lexical type variables, check their kinds in the active kind context, and instantiate the handler's leading `forall`s.
3. Elaborate expression operands at their declared types in the invocation's active kind and term contexts, preserving their typed open `PExp` representation.
4. (Planned) For each binding operand, extend the term context with a fresh variable of its declared domain, elaborate the body at its declared codomain, and form a checked lambda. Quote that closed lambda at `Exp (A -> B)`.
5. Apply the object-language handler to the typed quotations. Check the returned representation against `Exp R`, obtain/check its core result at `R`, and compare it with an optional independently authored reference expansion under the normal fuel bound.
6. Continue elaboration with the checked core result and the caller's expected type.

The implementation must reuse the regular contextual elaborator for both standard and user handlers. In particular, binding operands may occur beneath term and type binders; type aliases and imports must resolve identically for every author.

## Explicit limits and proof obligations

Version 1 starts in check mode: each expression and result type is declared.
The current executable subset accepts contextual expression operands and type
arguments. Scoped binding descriptors and existential result packages are
not yet implemented. The compiler still uses the declared reference
expansion to produce the core program and checks the generated object
representation against that result at the enclosing compilation boundary. It
does not introduce new type constructors or claim semantic preservation from
type preservation alone. A reference expansion is a test oracle, not a proof
for arbitrary handler programs; removal of that oracle requires an explicit
trusted contract and new parity evidence.

Before this protocol can be called usable, tests must cover independently authored binding and nonbinding handlers, both composition orders, term and type binder contexts, multiple imports, function/polymorphic and List/pair results, and definition-site helper names that collide with caller bindings. The legacy Boolean adapters must be disabled in the parity suite, and standard-library and user modules must traverse the same registration, checking, execution, and diagnostics code.

## Implementation sequence

1. Land this contract and generic explicitly typed expression operands/results.
2. Add type-argument descriptors and kind-checked instantiation.
3. Elaborate expression and type arguments in caller contexts (implemented; binding descriptors remain open).
4. Add scoped binding descriptors using contextual elaboration and checked quotations.
5. Migrate `let`, `if`, and `when` through the shared public registration path; test against old adapters before deleting them.
6. Complete the acceptance matrix above, update the trust-boundary guide, then close #67 only when all gates pass.
