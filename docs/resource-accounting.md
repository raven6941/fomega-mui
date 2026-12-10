# Resource accounting

The staged accounting contract and failure semantics are in
[`resource-ledger-design.md`](resource-ledger-design.md). This page records
which parts are implemented today.

The CLI keeps expansion work separate from runtime reduction. `--expansion-fuel
N` supplies separate per-phase counters owned by one compilation session:
object-language `Exp` evaluation and syntax-template rewrite steps. Nested
handlers and imported templates share their respective counter and cannot reset
it. Object-language evaluation counts visited term nodes, including terms
produced by substitution; template expansion counts matched rewrite steps.
Diagnostics identify the phase and consumed/allowed units, without treating
the two kinds of work as one total-cost measure.
If the CLI option is omitted, object-language expansion defaults to 1,000,000
node visits and template rewriting retains its 10,000-step limit; supplying
`N` sets both phase limits to `N`.

For example, `nested-open-if.fw` succeeds with an expansion budget of 5000 and
fails at 3000. An imported `syntax-object` handler also exhausts at 20000
visits; before the shared ledger, it succeeded because each individual
object-language expansion check received a fresh allowance. The regressions in
`tests/run.sh` preserve these behaviors. A recursive template in the root
module and the same recursive template reached through an import both exhaust
at a caller-specified 12 rewrite steps. Import parsing and traversal themselves
remain outside the accounting boundary. `template-budget-one.fw` succeeds with
exactly one rewrite step available, establishing the at-limit behavior for the
template counter.

This ledger is an incremental boundary, not a complete compiler resource
accounting system. It does not yet bound host-side type checking, type
normalization, surface substitution, generated syntax size, import traversal,
or file size. Final runtime evaluation is separately controlled by
`--fuel` or `--weak-head --fuel`; it does not spend the expansion budget.
Until the remaining work is accounted for, external timeouts remain appropriate
for adversarial inputs.
