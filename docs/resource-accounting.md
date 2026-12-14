# Resource accounting

The staged accounting contract and failure semantics are in
[`resource-ledger-design.md`](resource-ledger-design.md). This page records
which parts are implemented today.

## Bounded source and import work

Each compilation session has a source-byte ceiling and module-visit ceiling.
`--source-bytes N` defaults to 67,108,864 bytes. The root source and imported
sources share this ceiling. Canonical paths are read once per session and kept
in a source cache, so module loading a root after CLI parsing does not charge or
read those bytes again. Reads stop when the remaining allowance is exceeded;
the compiler consumes at most one byte beyond the configured limit to
distinguish exact-limit EOF from over-limit input.

`--module-visits N` defaults to 10,000 and counts each module load, including
the root module and repeated traversals through import diamonds. Recursive
imports share the session counter. Limit errors use `E_SOURCE_BYTES_LIMIT` or
`E_MODULE_VISITS_LIMIT` and report phase, attempted work, limit, and source path
in human and JSON output. CLI tests cover exact-limit success, one-unit-over
exhaustion, and byte exhaustion while reading an imported dependency.

`--parser-nodes N` defaults to 2,000,000 and charges tokens as the tokenizer
creates them, then charges each located and erased syntax node. The counter is
shared across root and imported modules; exhaustion reports
`E_PARSER_NODES_LIMIT` and the source currently being parsed. `--parser-depth
N` defaults to 2,048 and bounds recursive parser calls, including calls across
wide lists, reporting `E_PARSER_DEPTH_LIMIT`. These checks bound parser token
and AST construction and parser stack growth.

`--lexical-resolution-nodes N` defaults to 2,000,000 and shares its allowance
across the compilation session. It charges the preliminary reservation scan
and each surface node visited/rebuilt by lexical binding resolution. This
counts traversal and output-tree work but is not a byte-accurate allocation or
total-memory limit. Exact-limit and one-unit-under CLI tests cover both a root
term and a module that imports a prelude; the module test verifies that the
shared counter reports the active source.

`--expansion-created-nodes N` defaults to 2,000,000 and charges the full surface
tree returned by each syntax-template rewrite, across nested expansions and
imports. This closes the output-size gap left by counting only rewrite steps.
Exact-limit and one-unit-under checks use the imported `unless` template and
verify the `E_EXPANSION_CREATED_NODES_LIMIT` phase and source. The count covers
emitted rewrite subtrees, not each temporary allocation made during template
substitution or hygiene processing.

Total heap and wall-clock time remain outside these node-work counters and the
resource guarantee.

## Bounded surface substitution

`--substitution-fuel N` defaults to 1,000,000 node visits. Contextual module
definition expansion, syntax-template substitution, object-syntax reference
preparation, and module `main` share this counter. Core-only module mains use
shared call-by-name definition references and do not expand definitions at each
use. Each input surface node visited by a substitution is charged;
when a term definition is inserted, each core term node copied to surface form
is charged as well. Exhaustion uses `E_SUBSTITUTION_LIMIT` and reports the
source path, phase, attempted count, and limit. Successful JSON check/run/core
records include resource counters. Tests first measure a module's work, then
prove success at exactly that limit and failure one unit below it.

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
at a caller-specified 12 rewrite steps. Import traversal is bounded, and
parsing is charged to the shared parser budgets. `template-budget-one.fw` succeeds with
exactly one rewrite step available, establishing the at-limit behavior for the
template counter.

## Bounded final core and output

`--generated-nodes N` defaults to 1,000,000 and counts the final checked term
plus its normalized result type before formatting. It reports
`E_GENERATED_NODES_LIMIT`; successful JSON records include
`generated_core_nodes`. This measures the emitted core artifact, not all
intermediate syntax or peak compiler memory.

`--output-bytes N` defaults to 16,777,216 and caps the complete successful
stdout record, including its trailing newline. It reports
`E_OUTPUT_BYTES_LIMIT`. The cap is checked after formatting the complete record,
so it limits delivered bytes but not peak formatting-buffer memory. Diagnostics
written to stderr are outside this output limit.

Both counters have CLI regressions that first measure the required amount, then
check exact-limit success and one-unit-under failure.

## Bounded checking and type computation

`--checker-fuel N` defaults to 50,000,000 visits. It charges recursive kind
checking, term inference, and bidirectional checking. `--normalization-fuel N`
defaults to 50,000,000 (current recursive List examples require more than 10
million visits) and charges type normalization, type substitution
performed by type application/normalization, and structural type equality.
Both counters share the compilation session across imported module definitions,
object-syntax operands, typed quotation checks, and the final program.
Exhaustion reports `E_CHECKER_LIMIT` or `E_NORMALIZATION_LIMIT`, the phase,
attempted visit count, limit, and current module/source path. Neither counter is
used for term-node reduction; runtime still uses its separate fuel option.
Runtime `fold`/`unfold` guards compare type annotations and now charge the
session normalization ledger. The `runtime-unfold-meter.fw` regression sets a
budget that is sufficient to check the program but exhausted by the equality
work during evaluation, producing `E_NORMALIZATION_LIMIT`.

CLI tests derive each budget from measured work, establish exact-limit success
and one-unit-under exhaustion, and repeat the checks on an imported module so
nested module work cannot reset the allowance.

This ledger is an incremental boundary, not a complete compiler resource
accounting system. Lexical-resolution copies, checker and normalization work
outside the metered compilation call paths, intermediate generated syntax,
total heap, and wall-clock time remain unaccounted. Surface
substitution node visits and inserted core-node copies are bounded, but type
expansion and other module-copying paths remain outside that counter.
Final runtime evaluation is separately controlled by
`--fuel` or `--weak-head --fuel`; it does not spend the expansion budget.
Until the remaining work is accounted for, external timeouts remain appropriate
for adversarial inputs.
