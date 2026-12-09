# Indexed expression library experiment

`examples/modules/indexed-expr-lib.fw` defines an `Expr A` recursive family
with natural and Boolean literal cases. Each literal case carries Leibniz
equality evidence (`Eq Nat A` or `Eq Bool A`), and `caseExpr` passes that
evidence to its handler. The `Add` case carries two recursive `Expr Nat`
children and `Eq Nat A`, so addition can only produce an integer-indexed
expression. `evalExpr` recursively evaluates those children and uses equality
transport (`subst`) to return a result at the requested index.

`indexed-expr-bool.fw` evaluates a Boolean literal through the imported library.
`indexed-expr-add.fw` and `indexed-expr-add-even.fw` check the parity of `1 + 2`
and `1 + 1` respectively. `indexed-expr-bad-index.fw` tries to declare an
integer literal as an `Expr Bool`; the checked module loader rejects the
declaration because its inferred recursive type is indexed by `Nat`.

This GADT-like encoding uses only Fωμi types, recursive types, polymorphism,
and library equality witnesses. It adds no compiler or kernel form. The
experiment has no source-level `data` declaration or pattern-matching syntax,
and only one recursive constructor. It demonstrates a useful indexed family
and typed eliminator, not a complete user-facing GADT facility.
