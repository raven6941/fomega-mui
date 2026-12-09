# Module syntax templates

Modules can declare a bounded first-order rewrite rule:

```lisp
(syntax unless
  (unless $condition $body)
  (if $condition no $body))
```

The rule's pattern must start with its declared name. An atom beginning with
`$` binds the corresponding expression; the same placeholder may occur more
than once only when the matched expressions are equal. The template substitutes
those expressions, then the result is recursively expanded. A module can import
the rule and use it in its `main` expression without changing the reader or
kernel. `examples/modules/unless-syntax-demo.fw` imports such a rule, expands to
the existing surface `if`, and exercises the checked object-language `if`
expander and Boolean evaluator.

Template-introduced `lam`, `let`, and `tlam` binders are now renamed to fresh
internal names automatically, along with their template-local references.
Matched operands are inserted after that renaming, so a caller's identifier
cannot be captured by an introduced binder. A macro can intentionally bind a
caller identifier by writing `(bind $name)` in the binder position; the
`intentional-binding-syntax.fw` fixture exercises this explicit operation.
The expander rejects a binder placeholder without `(bind ...)` and rejects a
binding descriptor whose matched operand is not an identifier.

The compatibility marker `(fresh hint)` remains available. Repeating the same
hint within one expansion reuses that identifier; each separate macro call
gets a distinct one. The expander avoids every identifier found in the call's
source expression and syntax declarations. The regression in
`examples/modules/hygiene-syntax.fw` demonstrates that the inserted body still
refers to an outer `temp` when the template introduces its own `temp` binder.
It nests two calls to the same rule and checks that each expansion gets its
own generated name. `examples/modules/repeated-fresh-hints.fw` separately checks
that two nested uses of `(fresh temp)` receive the distinct names
`__syntax_temp_0` and `__syntax_temp_1` under a type binder.
This gives supported term templates a shared hygienic binder-introduction
path. Literal free identifiers are resolved at the definition site as
described below. Syntax forms outside the supported binding grammar remain
subject to the documented compatibility limits.

Template free references now resolve against the term and type declarations
visible where the rule is defined. A client binder with the same spelling
cannot capture a library helper inserted by the template;
[`definition-site-syntax.fw`](../examples/modules/definition-site-syntax.fw)
checks this behavior. Errors in recursively generated syntax include the
macro call chain; `nested-syntax-origin.fw` checks `outer -> inner` reporting.
These are definition-environment snapshots and diagnostic traces, not yet
per-identifier scope identities or source-span origin records. Matched operands
still retain their written names. A module-main typechecking failure also
reports the successful macro expansion chain and macro definition locations;
the trace is attached to the root expression and does not identify the exact
nested generated node that failed.

Rule matching and template substitution are currently implemented in the
OCaml module loader. A fixed 10,000-step expansion budget rejects recursively
expanding rules; `examples/modules/bad-syntax-fuel.fw` checks this error path.
Nested expansion diagnostics include the main expression location, each
participating definition location, and the template use site for generated
nested macro calls. Calls nested inside arbitrary source operands still use
the module-main location. The successful result still passes through the
existing parser, trusted type checker, and registered Fωμi expander. This is a
syntax-template bootstrap
mechanism, not an object-language macro API: it has no source-span mapping,
phase separation model, or a full macro scope system. It supports one rule per
name and does not yet provide a library author the same control as the compiler
over parsing, expected types, and diagnostics. These limits keep the module
extension criterion partial.
