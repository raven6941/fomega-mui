# Compilation resource ledger design

This is the design deliverable for roadmap issue [#68](https://github.com/raven6941/fomega-mui/issues/68). It specifies an incremental accounting boundary. It does not claim that all listed resources are currently bounded.

## Goals

1. A nested extension, template, or imported helper cannot create a fresh allowance and thereby reset the caller's remaining compilation work.
2. Exhaustion is a compilation error, never a type mismatch, failed equality, accepted partial result, or fallback to another lowering path.
3. Each error names the phase, stable error code, source/expansion origin, observed work, and configured limit.
4. Runtime reduction retains its own budget and semantics. `--fuel` and `--weak-head --fuel` never consume compilation work.
5. Every charge point corresponds to work we can actually bound. Do not describe a term-node counter as covering copying, normalization, bytes, or wall time.

## Ledger model

A compilation owns one ledger from the first module read through checking and any compile-time expansion. Nested imports and extension callbacks borrow it; they cannot allocate or replace it. The ledger contains cumulative counters and optional ceilings by phase, plus a total work ceiling. The initial implementation may use a single total unit where operations are comparable; where they are not, preserve separately named counters and limits instead of pretending unlike costs have the same weight.

```text
CompilationLedger {
  limits: { total, parse_bytes, module_count, syntax_nodes,
            template_steps, generated_nodes, expansion_steps,
            checker_steps, normalization_steps }
  used:   { ...same counters... }
  origins: current source and expansion trace
}

RuntimeBudget { strategy: Full | WeakHead, remaining_steps }
```

The concrete representation is provisional. The invariants are stable: one
ledger per compilation, monotone counters, checked arithmetic, explicit phase
limits, and a separate runtime budget.

## Charge points and current coverage

| Phase | Charge unit | Current status |
| --- | --- | --- |
| Read/parse | source bytes, parser nodes, recursive parser calls | Source bytes are bounded per compilation (64 MiB default) and cached once by canonical path. `--parser-nodes` charges tokenizer entries and located/erased syntax nodes (2,000,000 default); `--parser-depth` caps recursive parser calls (2,048 default), shared across imports. Lexical-resolution copies remain outside these counters. |
| Imports | visited module, imported bytes | Module visits are bounded per compilation (10,000 default), including the root and repeated diamond traversals; imported bytes share the source-byte limit. |
| Template expansion | matched rewrite steps; generated nodes remain uncounted | A per-compilation template-step counter is shared by recursive expansion and imported modules. Default 10,000; `--expansion-fuel N` sets this limit to `N`. |
| Object-language expansion | reduction visits, including produced terms | A separate per-compilation node-visit counter is shared through nested expansion evaluation and reference checks. Default 1,000,000; `--expansion-fuel N` sets this limit to `N`; runtime fuel remains separate. |
| Surface substitution | visited/copied input and output nodes | `--substitution-fuel` bounds visited surface nodes and core term nodes copied into replacements, shared across module definitions, templates, and main. Other type expansion and copying paths remain outside this counter. |
| Kind/type checking | recursive kind/type rule visits | `--checker-fuel` bounds recursive kind and term checking (50,000,000 default; current typed-metaprogramming tests exceed 10 million), shared across imports and elaboration. |
| Type normalization/equality | normalization/substitution/equality visits | `--normalization-fuel` bounds type normalization, type substitution, and structural type comparison (50,000,000 default; current recursive List examples exceed 10 million). Exhaustion remains distinct from inequality. |
| Final artifact and output | final checked core/type nodes; successful stdout bytes | `--generated-nodes` bounds the final term and normalized result type (1,000,000 default), not intermediate syntax or peak memory. `--output-bytes` bounds the fully formatted successful stdout record including newline (16 MiB default); the check occurs after formatting. |
| Runtime evaluation | strategy-specific reduction steps | Separately bounded by `--fuel` or `--weak-head --fuel`; fold/unfold type-guard comparisons charge the shared session normalization ledger. |

Counters must charge before an operation can exceed its cap. For recursive
operations, charge at each recursive visit and check before allocating the
next output node. Operations with hidden proportional copying must count
copied nodes/bytes, or be rewritten to share immutable structure. Any operation
that cannot yet be charged remains explicitly outside the resource guarantee
and adversarial runs retain an external timeout.

## Failure contract

Represent exhaustion as a typed error such as:

```text
Resource_limit {
  phase = Template_rewrite;
  code = "E_RESOURCE_TEMPLATE_STEPS";
  used = 12001;
  limit = 12000;
  origin = [ "unless defined at lib.fw:8:3"; "called at app.fw:12:5" ];
}
```

Human output should include the phase and origin chain. Machine-readable CLI
output should use stable fields (`kind`, `code`, `phase`, `used`, `limit`,
`source`, `span`, `expansion_trace`) with no unstable exception text as its
only signal. Do not catch exhaustion under generic `Failure`, `Calculus.Error`,
or type-equality paths. A compilation result is committed only after the
entire output has been checked; on exhaustion, no partial core or runtime
result is returned as success.

## Delivery order

1. Keep the shared object-language expansion budget and its existing nested-call tests; make its exhaustion type distinct end-to-end.
2. Share a phase-specific template rewrite counter across recursive expansion and imported modules, with phase-specific exhaustion diagnostics. Generated-node accounting remains outstanding. Test recursive templates and nested imports that invoke handlers.
3. Bound source bytes and module visits with `--source-bytes` and `--module-visits`; import traversal and imported bytes share one session. Bound surface substitution visits and replacement-copy nodes with `--substitution-fuel`.
4. Bound final checked core/type size with `--generated-nodes` and fully formatted successful stdout bytes with `--output-bytes`. These post-compilation checks do not bound intermediate syntax, formatting peak memory, or total heap.
5. Instrument kind checking, term checking, type normalization, and equality so exhaustion cannot masquerade as a type error or inequality. (In progress: `--checker-fuel` and `--normalization-fuel` now cover core/module/surface checks; typed quotation and evaluator edge paths still require audit.)
6. Add stable structured `check`, `expand`, and `run` CLI results and compose flags with a parser rather than enumerating argv combinations. Keep runtime strategy and budget explicit.
7. Pin/test the documented toolchain and run the external-directory walkthrough. Retain wall-clock timeouts until every expensive host operation has a measured bound.

## Required evidence

For each added counter, include one success-at-limit and one exhaustion-over-limit case, plus a nested case proving that a recursive handler, template, or import cannot reset it. Test diagnostics for code, phase, consumed work, and source/origin chain. Prove a runtime-fuel failure does not spend or alter compilation-ledger counts, and prove an expansion-ledger failure does not produce a runtime result. Track unbounded operations in `docs/resource-accounting.md` until their charge points land.
