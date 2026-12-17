# Object-language module graph order

The object-language loader returns canonical module IDs in dependency-first
depth-first postorder. It visits a module's imports in source order, so the
first dependency encountered in a diamond determines where that shared
dependency appears in the result.

Repeated imports that resolve to the same canonical path contribute one entry
to the returned graph. This includes aliases such as `child.fw` and `./child.fw`
and shared dependencies reached through separate branches. The first visit
determines the entry's position. The current implementation still reads a
shared module once per import edge; it deduplicates the returned path list, not
the traversal itself.

Cycle detection uses the active import chain. A path repeated after its earlier
visit has returned is not a cycle. Missing paths and unsupported builtin IDs
remain errors. Supported builtin IDs are included in the same ordered result.

This loader stage returns paths only. The OCaml bootstrap remains the reference
for declaration merging: importing a file more than once deduplicates its
declarations by canonical source path, while conflicting declarations from
different files are errors. The object-language loader does not yet return
declarations or source provenance, so those behaviors still need parity tests
when declaration collection is added. Malformed module-form parity also remains
open.
