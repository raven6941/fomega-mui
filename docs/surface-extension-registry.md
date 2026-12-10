# Surface extension registry

Each CLI compilation owns a fresh surface-expansion session. The standard
`let`, `if`, and `when` forms are cases in the context-aware elaboration
traversal rather than separate compiler callbacks. The same traversal handles
the seven Fωμi term constructors and derived `fix`, carrying the kind and term
contexts, expected type, type-alias resolver, source origins, and shared
expansion budget into recursive calls.

The host API exposes `register_surface_extension`. A callback receives the
current expected type and returns replacement surface syntax. The elaborator
then processes that replacement in the exact lexical context where the
extension appeared, checks its type, and builds the typed representation.
`tests/contextual_elaboration.ml` registers one `choose` rewrite and exercises
it at top level, in an application argument, inside term and type binders, in
a higher-kinded type application, in fold/unfold payloads, in a derived `fix`
operand, and in an arbitrary `let` body. This is a host-side rewriting API;
the test does not establish object-language library parity or semantic
preservation for arbitrary rewrites. A module test registers the same
`choose` callback and exercises it in both a definition body and module `main`,
including module alias resolution.

The separate `register_extension` callback API remains for closed handlers
that return both a core term and an object-language `Exp` result. The bridge
checks the declared core type, checks the `Exp A` index, and compares the
evaluated result with the quotation of the supplied core term under fuel.
Modules can use legacy two-Boolean `syntax-object` forms or
`syntax-object/v1` descriptors for kind-checked type arguments, explicitly
typed expression operands, and a declared result. V1 elaborates those
operands in the active caller kind/term context and accepts one scoped binding
descriptor, represented to the handler as `Exp (A -> B)`. A library-authored
`let-one` example tests this beneath term and type binders. V1 uses a
host-compiled reference by default, while `(generated-only)` opts into an
authoritative typed-Exp artifact with root/nested Boolean execution. The
legacy adapter remains closed and Boolean-specific.

Module `main` and definition bodies containing contextual surface forms enter
the context-aware traversal. Core-only definition bodies retain the direct
core parser path; all are still checked by the kernel. Surface templates are
expanded first, visible module values are substituted, and aliases are resolved
in annotations and extension-bearing forms. Type aliases and syntax helpers
remain sequential and module-scoped.
The module loader still lowers `data` declarations on the host. Multiple
binding descriptors, general helper resolution across independent imports,
and standard-library parity are not yet established for imported
object-language handlers.

All callbacks are host-trusted. The checker validates generated core terms and
typed representations, but type preservation does not prove that a rewrite
matches the programmer's intended semantics.
