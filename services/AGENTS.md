# Kotlin services

One Gradle build. Check with `cargo xtask check services`. Run one test with
`cargo xtask heavy -- ./gradlew :realm:test --tests '<pattern>'` from `services/`.
[DEVELOPMENT.md](DEVELOPMENT.md) says which project owns what and which Java version each needs.

- **Extensions.** Give an operation with one natural receiver an extension beside the capability it serves:
  a property for a cheap, pure value, a function for an action, I/O or expensive work. Private state and
  polymorphism stay on the owner. Top level functions are for factories, entry points and coordination.
- **Context parameters.** Use `context(name: Type)` for scoped capabilities such as authored reads, edits
  and telemetry, and `_` when only passing one on. Pass the inputs of an operation as normal parameters,
  and give a lasting dependency an owner with a lifecycle.
- **Values.** Prefer immutable data, typed identifiers and sealed types with an exhaustive `when`. Use
  named arguments and small DSLs where they make a call clearer, without deep nesting.
- **Coroutines.** Every scope has an owner, and cancellation is always passed on.

## Generated code

Write plain Kotlin when it is enough. For typed APIs or repeated wiring, extend the KSP processors in
`sdk/typewriter-codegen`. A reader must be able to predict the output from the declaration, and an error
must point at that declaration. Cover rejected inputs and their messages in the generator tests.
