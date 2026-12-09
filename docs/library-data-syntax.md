# Parameterized sum declarations

Modules accept a restricted declaration such as:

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
`*`; constructors have anonymous fields; recursive fields, indexed/GADT
constructors, source pattern matching, exhaustiveness checking, and custom
eliminators are not supported by this syntax.

This is compiler-owned surface sugar in `module_system.ml`, not a user-defined
macro or a library extension. It demonstrates how a convenient declaration
can lower to the core and makes the host privilege explicit. Demos and CI
cover `Color`, parameterized `Maybe`, both constructor branches, and rejection
of empty declarations and unknown field types.

Run the examples with:

```sh
./bootstrap --fuel 1000 examples/modules/data-color-red.fw
./bootstrap --fuel 1000 examples/modules/data-color-blue.fw
./bootstrap --fuel 1000 examples/modules/data-maybe-some.fw
./bootstrap --fuel 1000 examples/modules/data-maybe-none.fw
```
