# Object-language normal-form analysis

`normalFormExp` is an Fωμi term of type `forall A. Exp A -> Bool`. It
recursively inspects a closed represented term and returns true when no term
beta redex, type-application redex, or `unfold (fold ...)` redex occurs at any
node. It traverses abstractions and all constructor children. Applications
are rejected when their function is a represented abstraction; type
applications are rejected when their operand is a represented type
abstraction; unfolds are rejected when their operand is a represented fold.

The operation uses the object-language `matchExp`, `matchAbs`, and
`matchTAbs` eliminators. It instantiates the closed `Exp` wrapper at a constant
Boolean representation family so abstraction bodies can be opened with a
dummy variable. Quantified bodies are traversed through their `UnderAll` and
`StripAll` witnesses. It checks term-level redexes; it does not classify
type-level beta redexes inside annotations or define eta-normality.

CI checks identity, polymorphic identity, and a fold as normal; it rejects
term application, type application, unfold-of-fold, and redexes nested under
both a term abstraction and a type abstraction. Evaluation is fuel bounded. These tests
exercise a useful analysis but do not establish a canonical normal-form
algorithm for every representable inhabitant.

Implementation: [`src/core/typed_exp.ml`](../src/core/typed_exp.ml). Tests:
[`tests/typed_exp_is_abs.ml`](../tests/typed_exp_is_abs.ml).
