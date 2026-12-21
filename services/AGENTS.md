# Kotlin services

- Give operations with one natural receiver an extension near the capability it serves.
  Use properties for cheap, pure values and functions for actions, I/O or expensive work.
  Keep private state and polymorphic dispatch on the owner. Use top-level functions for
  factories, entry points and coordination without a receiver.
- Use `context(name: Type)` for scoped capabilities such as authored reads, edits and
  telemetry. Use `_` when only forwarding context. Establish context at clear boundaries,
  pass operation inputs explicitly and give persistent dependencies a lifecycle owner.
- Prefer immutable values, data classes, typed identifiers, sealed alternatives and
  exhaustive `when`. Preserve nullability. Use named arguments, defaults and scoped DSLs
  where they clarify calls. Keep receiver nesting shallow.
- Use suspending functions and structured concurrency. Give scopes an owner and preserve
  cancellation.

## Generation

Use Kotlin directly where it suffices. For typed APIs or repeated wiring, extend KSP and
KotlinPoet in `sdk/typewriter-codegen`. Shared contracts live in `../skir-src/`.

Keep generation deterministic and inspectable from the declaration. Report errors at the
offending declaration. Regenerate and compile representative callers. Cover rejected inputs
and diagnostics in the existing generator tests.
