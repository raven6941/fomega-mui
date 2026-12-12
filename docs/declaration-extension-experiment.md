# Library declaration extension experiment

## Question

Can the current object-language extension API let a library author write a
parameterized data declaration plus constructors and an eliminator, with no
compiler change?

The bounded experiment compares the current host-owned `(data ...)` lowering
([`docs/library-data-syntax.md`](library-data-syntax.md)) with the expression
extension used by the query/binding demo
([`docs/library-query-binding-demo.md`](library-query-binding-demo.md)). A
candidate module form would resemble:

```lisp
(syntax-declaration/v1 data
  (data $Name (($A *)) ($Ctor ...))
  ...
  (type $Name ...)
  (def $Ctor ...)
  (def case-$Name ...))
```

The implementation would need to return an ordered group of checked module
declarations so later declarations and clients can refer to the generated
names.

## Result

The current protocol cannot express this. `syntax-object/v1` runs at expression
positions, receives typed expression/type/binding operands, and returns one
checked `Exp R`. It has no module syntax operand, no module type/term scope
record, and no result type for a list of declarations. The module loader
recognizes `data`, `type`, `def`, and syntax declarations as host-owned
module forms; a library handler cannot introduce a new form at that level.

An ordinary module can define a Church-encoded `Color A`, its constructors,
and an eliminator by hand as typed module declarations. That demonstrates the
representation, but it does not implement a reusable declaration extension:
the declarations are still individually authored and checked by the module
loader. The current host-owned `(data ...)` lowering does provide a convenient
declaration form, but moving another special lowering into `module_system.ml`
would fail the experiment's library-extensibility objective.

## Minimal missing capability

A declaration protocol would need a public, scoped boundary with these parts:

1. A library-visible representation of a declaration invocation and its
   source origin, including type and term declarations.
2. A module context containing imported declarations, local type/term names,
   kinds, exports, and the stable identities of existing bindings.
3. A result containing an ordered set of proposed declarations and their
   introduced names. The module system must resolve those names once and keep
   their identities stable across subsequent declarations and imports.
4. A defined recursion and visibility rule: which declarations may refer to
   each other, and which become visible to later forms.
5. A return path through the existing trusted kind checker and term checker
   for every generated declaration, with source attribution from generated
   form and call site. A handler cannot assert unchecked kinds or types.

The expression-only protocol lacks items 1–4. The kernel can already check the
core types and terms in item 5 after lowering; the missing work belongs at the
module/scope boundary. Indexed declarations, exhaustiveness checking, and type
inference remain separate capabilities.

## Decision

Do not add a per-type host lowering for Maybe, Tree, or a GADT. Keep the
current `(data ...)` form documented as host-owned, and defer library-authored
declaration generation until the scoped declaration protocol above has a
separate specification and acceptance tests. The ordinary query/binding
extension remains usable through the public expression API without this
capability.
