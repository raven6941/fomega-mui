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
integer literal as an `Expr Bool`, and `indexed-expr-bad-add-child.fw` tries to
pass a Boolean literal to `Add`. The checked module loader rejects both: the
first has the wrong result index and the second supplies a child outside the
constructor's `Expr Nat` domain.
`indexed-expr-case-int.fw` directly calls the library's `caseExpr` eliminator
with all three typed handlers; it selects the integer branch without a
compiler pattern-matching hook.

This GADT-like encoding uses only Fωμi types, recursive types, polymorphism,
and library equality witnesses. Its equality type is Leibniz equality,
`forall P. P A -> P B`, matching the witness shape used by the Brown
representation's index transport. The use differs: the representation carries
witnesses for term abstractions, quantified types, and recursive constructors,
while `Expr` carries `Eq Nat A` or `Eq Bool A` to refine a GADT-like result
index. The library-defined `caseExpr` unfolds the recursive type and applies
an exhaustive set of typed handlers; `evalExpr` uses it with `subst` to
transport each branch result. CI checks integer, Boolean, and recursive `Add`
branches plus invalid indices and children. This needs no new reader or kernel
hook. The experiment still has no indexed source `data` declaration, pattern
syntax, exhaustiveness diagnostics, or general constructor generator; it is a
typed library eliminator, not a complete user-facing GADT facility.
