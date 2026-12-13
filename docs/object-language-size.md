# Object-language size of represented terms

`sizeExp` is an ordinary Fωμi term with type `forall A. Exp A -> Nat`, where
`Nat` is Church-encoded. It folds over all seven `PExpF` constructors and
counts each constructor as one node plus the sizes of its represented
children. It traverses term and type abstraction bodies as well as
applications, type applications, folds, and unfolds.

The representation is closed: `sizeExp` instantiates `Exp` at a constant
family whose values are Church naturals. For a term abstraction it supplies
zero as a placeholder variable value; the size algebra ignores variable
payloads. For a type abstraction it uses the supplied `UnderAll` and
`StripAll` witnesses to map the size fold through the quantified body and
open it at the representation's canonical type inhabitant. These choices let
the object-language fold inspect bodies without a host traversal of the
represented AST.

CI checks size parity on closed examples containing all seven term
constructors and checks the exact count of two for `λx:Bool. x`. Parity is a
bounded regression across constructors, not a proof that the size operation
matches every possible source representation. Evaluation uses a fuel bound.
This demonstrates structural analysis; a general unquoter and execution of
generated `Exp` output remain open.

`sizeExp` is implemented in [`src/core/typed_exp.ml`](../src/core/typed_exp.ml) and exercised in
[`tests/typed_exp_is_abs.ml`](../tests/typed_exp_is_abs.ml).
