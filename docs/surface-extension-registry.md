# Surface extension registry

The generic surface dispatcher now looks up an expression's head name in the
registry owned by its compilation session rather than matching the built-in
names itself. Each CLI compilation creates a fresh session; the `let`, `if`,
and `when` adapters register through that session's same mechanism. Registrations
made by one compilation cannot affect another. A registered callback can
turn its input into a form consumed by an object-language expander; the CI-only
`choose` extension delegates to the existing Fωμi `if` expander as a concrete
example.

Every callback result crosses the same validation boundary. The checker
requires the callback's core program to have its declared type, requires its
object result to have type `Exp A` for that type, and compares the evaluated
object result with the checked quotation of the core program under fuel.
Duplicate extension names are rejected. This validates typing and agreement
with the supplied core term; it does not prove that the callback's core term
matches the intended source semantics.

Callbacks also receive `expected_type : ty option`. The `compile_closed`
entrypoint accepts `~expected_type`; both registered expansions and ordinary
core expressions are checked against it by `Calculus.check`. CI passes `Bool`
through the registered `choose` callback and rejects the same expansion when
the caller asks for a function type. Expected types are currently checked at
the extension result boundary. An application uses the inferred function domain
as the expected type for its argument, and an `if` passes an expected result
type to both branches. CI checks a nested `choose` argument this way and rejects
it when a function value is expected. This is limited propagation for closed
expressions. The restricted `let` bridge passes its annotation to an extension
in the right-hand side and the bound function's domain to an extension in its
argument position. CI checks both paths. Expected types are not yet threaded
through general binders, modules, or elaboration contexts.

This is a host-OCaml registration API, not yet a user/library syntax API.
Extensions still supply their own parsing/shape handling in the callback,
there is no syntax-object hygiene or source-span mapping, and callbacks are
compiler-trusted OCaml code. Session-local storage prevents accidental
cross-compilation registration leakage but does not yet provide lexical
scope identities, expansion provenance, or hygiene. The registry removes built-in name matching from
the generic dispatcher but does not yet satisfy standard-library/user
extensibility parity.
