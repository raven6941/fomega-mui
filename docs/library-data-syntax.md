# Parameterized sum declarations

Modules accept non-recursive declarations such as:

```lisp
(data Maybe ((A *)) (Nothing) (Just A))
```

This declares a non-recursive, parameterized sum. Its type is generated as a
Church encoding, `forall R. R -> (A -> R) -> R`; `Nothing` and `Just` are
generated as polymorphic constructor functions. A nullary sum can be written
as `(data Color () (Red) (Blue))`. Programs eliminate these values by applying
them to one handler per constructor.

The module loader translates each declaration into an ordinary checked type
alias and checked term definitions. The trusted kind checker and term checker
validate the generated forms. Parameter kinds are currently restricted to
`*`; constructors have anonymous fields; indexed/GADT constructors, source
pattern matching, and exhaustiveness checking are not supported.

One narrow recursive shape is also accepted:

```lisp
(data List ((A *)) (Nil) (Cons A (rec A)))
(data Tree ((A *)) (Leaf A) (Node (rec A) (rec A)))
```

`(rec A)` marks a field of the declared recursive type (`List A` or `Tree A`
above). The loader generates an iso-recursive `μ` alias, checked constructors,
and a `case<Name>` one-layer eliminator. This requires exactly one `*`
parameter and permits any number of recursive fields only at that same
parameter. The List demos exercise Nil and Cons; the Tree demo exercises a
constructor with two recursive children. CI checks types, bounded evaluation,
and rejection of `(rec B)`.

Both forms are compiler-owned surface sugar in `src/core/module_system.ml`, not a
user-defined macro or a library extension. They demonstrate checked lowering
and make the host privilege explicit; they do not establish extensibility
parity.

Run the examples with:

```sh
./bootstrap --fuel 1000 examples/modules/data-color-red.fw
./bootstrap --fuel 1000 examples/modules/data-color-blue.fw
./bootstrap --fuel 1000 examples/modules/data-maybe-some.fw
./bootstrap --fuel 1000 examples/modules/data-maybe-none.fw
./bootstrap --weak-head --fuel 100000 examples/modules/data-list-nil.fw
./bootstrap --weak-head --fuel 100000 examples/modules/data-list-cons.fw
./bootstrap --weak-head --fuel 100000 examples/modules/data-tree-node.fw
```
