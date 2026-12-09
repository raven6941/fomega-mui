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

Templates can introduce a fresh term identifier with `(fresh hint)`. Repeating
the same hint within one expansion reuses that identifier; each separate macro
call gets a distinct one. The expander avoids every identifier found in the
call's source expression and syntax declarations. The regression in
`examples/modules/hygiene-syntax.fw` demonstrates that the inserted body still
refers to an outer `temp` when the template introduces its own `temp` binder.
It nests two calls to the same rule and checks that each expansion gets its
own generated name.
This gives these first-order templates a basic hygienic binder-introduction
path, provided authors use `fresh` for introduced binders. Literal identifiers
in templates remain the author's responsibility.

Template free references now resolve against the term and type declarations
visible where the rule is defined. A client binder with the same spelling
cannot capture a library helper inserted by the template;
[`definition-site-syntax.fw`](../examples/modules/definition-site-syntax.fw)
checks this behavior. Errors in recursively generated syntax include the
macro call chain; `nested-syntax-origin.fw` checks `outer -> inner` reporting.
These are definition-environment snapshots and diagnostic traces, not yet
per-identifier scope identities or source-span origin records. Matched operands
still retain their written names, and nested typechecking diagnostics do not
yet report an expansion chain.

Rule matching and template substitution are currently implemented in the
OCaml module loader. A fixed 10,000-step expansion budget rejects recursively
expanding rules; `examples/modules/bad-syntax-fuel.fw` checks this error path.
Diagnostics identify the module path and rule name but do not yet include a
line/column expansion trace. The result still passes through the existing parser, trusted
type checker, and registered Fωμi expander. This is a syntax-template bootstrap
mechanism, not an object-language macro API: it has no source-span mapping,
phase separation model, or a full macro scope system. It supports one rule per
name and does not yet provide a library author the same control as the compiler
over parsing, expected types, and diagnostics. These limits keep the module
extension criterion partial.
