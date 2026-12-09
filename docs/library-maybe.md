# Module-authored recursive `Maybe`

`examples/modules/maybe-lib.fw` defines a Church-encoded Boolean result type,
an iso-recursive `Maybe` type operator, its `none` and `some` constructors, and
`caseMaybe`. The consumer modules import this library and exercise both
eliminator branches:

- `examples/modules/maybe-some.fw` selects the `some` handler and returns its
  Boolean argument.
- `examples/modules/maybe-none.fw` selects the `none` handler.

The type operator unfolds to a Church encoding of
`forall R. R -> (A -> R) -> R`. Constructors produce a `fold`ed value, while
`caseMaybe` uses `unfold` and applies the two handlers. All declarations are
ordinary typed Fωμi type aliases and term definitions; the library does not add
kernel forms. The example exercises module import, alias expansion, declaration
checking, and runtime evaluation of the imported library.

Run both demos with bounded evaluation:

```sh
./bootstrap --fuel 1000 examples/modules/maybe-some.fw
./bootstrap --fuel 1000 examples/modules/maybe-none.fw
```

`make test` checks the result type and the selected Church Boolean for both
paths. This is a manually authored encoding, not generated `data` syntax,
pattern-matching syntax, a GADT, or an object-language macro. Module imports
are currently expanded into the consumer by the host loader, so this does not
yet establish an independent user extension API or standard-library parity.
