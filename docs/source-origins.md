# Source origins through expansion

This increment implements compilation-local per-node provenance for source
expressions and lowered Fωμi terms. The map is keyed by physical AST-node
identity and is passed explicitly through parser resolution, lowering,
module loading, expansion, and typechecking. It does not alter the kernel AST
or use global mutable state.

Each origin contains a source path and span plus an ordered macro trace. A
macro frame records its name, definition/template location, and call/use
location. At expansion, template nodes are cloned with the new frame and
matched caller operands are cloned with their caller origin plus that frame.
Nested expansions append frames. Rewrites transfer origins to rewritten nodes;
source locations remain visible while private fresh names are used for binding
resolution.

## Executable evidence

The examples in `examples/modules/` exercise these paths:

- `bad-syntax-typed-output.fw`: an ill-typed template-generated atom points to
  its template location and the macro call.
- `nested-syntax-type-origin.fw`: an error in a nested template reports the
  inner template location and both outer and inner macro frames.
- `nested-syntax-origin-lib.fw` with `nested-syntax-origin-client.fw`: the
  same nested trace crosses an imported syntax definition and names both
  source files.
- `caller-operand-origin.fw`: an unbound identifier inserted from the call
  operand points to the caller's operand span and retains the macro frame.
- `ill-typed-caller-operand-origin.fw`: an ill-typed application inserted as
  the operand points to the failing caller expression and retains the macro
  frame.
- `hygienic-origin-under-binders.fw`: a valid hygienic template compiles under
  both a term binder and a type binder; the introduced binder is fresh while
  the inserted caller reference still resolves to the outer binder.

`tests/run.sh` asserts the stable source coordinates and trace fragments. A
standalone nested source expression also verifies that ordinary (non-macro)
errors select the innermost node location. The full CI build exercises the same
examples through the usual `make test` workflow.

## Limits

This is diagnostic provenance, not first-class lexical identity. Scope still
uses fresh internal strings. Some compiler-generated wrapper nodes have no
source text of their own; when an error is attached to one, the diagnostic
uses an available descendant or enclosing origin. Type nodes do not yet have
independent origin records. Runtime evaluation errors are not source-mapped,
and object-language metaprograms that construct arbitrary AST values do not
automatically receive source provenance. This work does not prove that an
expansion preserves semantics or types; the trusted checker remains the gate.

Issue #64 also covers same-name binders and imports, helper capture, caller
binding, nested expansion, independent compilation sessions, diamond/cycle
imports, and source-located failures. This PR supplies the per-node provenance
slice; it does not claim that all exit criteria have been met.
