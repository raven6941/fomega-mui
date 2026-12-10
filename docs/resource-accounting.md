# Resource accounting

The staged accounting contract and failure semantics are in
[`resource-ledger-design.md`](resource-ledger-design.md). This page records
which parts are implemented today.

The CLI keeps expansion work separate from runtime reduction. `--expansion-fuel
N` currently supplies one compilation-session budget for object-language `Exp`
evaluation used while checking built-in and module-authored surface
extensions. Recursive expansion handlers share that ledger. Each visit to a
term node consumes one unit, including visits to terms produced by substitution.
When the budget is exhausted, the CLI reports the phase and the consumed and
allowed node visits.

For example, `nested-open-if.fw` succeeds with an expansion budget of 5000 and
fails at 3000. An imported `syntax-object` handler also exhausts at 20000
visits; before the shared ledger, it succeeded because each individual
object-language expansion check received a fresh allowance. The regressions in
`tests/run.sh` preserve these behaviors. Import traversal and module loading
itself happen before this compilation-session budget begins.

This ledger is an incremental boundary, not a complete compiler resource
accounting system. It does not yet bound host-side type checking, type
normalization, surface substitution, generated syntax size, template-macro
rewriting, import traversal, or file size. Template expansion still has its own
fixed rewrite limit. Final runtime evaluation is separately controlled by
`--fuel` or `--weak-head --fuel`; it does not spend the expansion budget.
Until the remaining work is accounted for, external timeouts remain appropriate
for adversarial inputs.
