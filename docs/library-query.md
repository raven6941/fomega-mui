# Composable list query library

`examples/modules/query-lib.fw` imports the list mapping library, defines
filtering with the existing recursive fold, and exposes:

```text
query : (A -> Bool) -> (A -> B) -> List A -> List B
```

The query filters a source list with a predicate, then maps a projection over
the survivors. `query-demo.fw` imports this module, selects the `true` values
from `[true; false; true]`, maps Boolean negation, and uses the list
eliminator to observe the first result. CI checks the result type and value
using bounded weak-head evaluation.

The query operation is ordinary Fωμi library code composed through module
imports; it adds no reader, checker, or evaluator form. It demonstrates
runtime DSL composition, not syntax-extension composition or a full
SQL-style query language. The module loader still owns import resolution and
substitution.
