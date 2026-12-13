# Project layout

The repository separates the OCaml bootstrap from reusable object-language
modules and their consumers.

| Path | Contents | Trust status |
| --- | --- | --- |
| `src/core/` | OCaml syntax, source origins, parser, Fωμi checker/evaluators, typed representation builder, expansion/module bridges, and CLI | Compiler-owned bootstrap and trusted checking boundary |
| `src/lib/` | Reusable `.fw` modules such as `List`, `Maybe`, query combinators, syntax handlers, and binding forms | Ordinary checked Fωμi modules; they add no kernel forms |
| `examples/` | Runnable clients, language demonstrations, and intentionally invalid examples | Consumers of the bootstrap and library modules |
| `tests/` | Regression harnesses, test-only extension modules, and independent reference models | Verification inputs; not part of the shipped language library |

Imports are resolved relative to the importing file. A client under
`examples/modules/` therefore imports a library with a path such as
`../../src/lib/list-lib.fw`; a library in `src/lib/` imports a sibling by its
filename. This keeps existing relative-path semantics and canonical import
identity intact.

Some files under `examples/modules/` intentionally remain there even though
their names end in `-lib`: they are fixtures for compiler-owned `data`
declaration lowering, malformed-module diagnostics, expansion tracing, or
generated-program observation. The `builtin:typed-exp` and
`builtin:typed-exp/v1` imports are also still supplied by the OCaml bootstrap;
moving source files does not make that representation prelude user-authored.

The layout change is organizational. The Fωμi grammar, kernel, expansion
protocol, module loading semantics, and trusted boundary are unchanged.
