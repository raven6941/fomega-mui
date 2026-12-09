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

Rule matching and template substitution are currently implemented in the
OCaml module loader. A fixed 10,000-step expansion budget rejects recursively
expanding rules. The result still passes through the existing parser, trusted
type checker, and registered Fωμi expander. This is a syntax-template bootstrap
mechanism, not an object-language macro API: it has no source-span mapping,
phase separation model, or hygienic introduction of binders. It also supports
one rule per name and does not yet provide a library author the same control as
the compiler over parsing, expected types, and diagnostics. These limits keep
the module extension criterion partial.
