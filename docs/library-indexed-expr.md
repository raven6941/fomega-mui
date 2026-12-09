# Indexed expression library experiment

`examples/modules/indexed-expr-lib.fw` defines an `Expr A` recursive family
with natural and Boolean literal cases. Each case carries Leibniz equality
evidence (`Eq Nat A` or `Eq Bool A`), and `caseExpr` passes that evidence to
the corresponding handler. The library's `evalExpr` uses equality transport
(`subst`) to return a value at the requested index.

`indexed-expr-bool.fw` evaluates a Boolean literal through the imported
library. `indexed-expr-bad-index.fw` tries to declare an integer literal as an
`Expr Bool`; the checked module loader rejects the declaration because its
inferred recursive type is indexed by `Nat`.

This is a small GADT-like encoding using only Fωμi types, recursive types,
polymorphism, and library equality witnesses. It adds no compiler or kernel
form. The experiment covers only literal constructors: it has no recursive
expression children, addition case, source-level `data` declaration, or
pattern-matching syntax. It is evidence that an indexed type and equality-based
eliminator can be represented, not a complete GADT facility.
