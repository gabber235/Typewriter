# Skir contracts

Values that cross a process or a language are defined here, and Kotlin, Dart and Rust use the generated
types directly. Check with `cargo xtask check protocol`.

## Shaping a contract

- Model the lasting concept, not the route, table or index behind it. Return complete results. Splitting,
  transfer IDs and size limits belong to the transport.
- Queries read, commands ask for a change, events report a finished one. Keep read and write shapes
  apart, and send a reference or summary when the caller needs only part of a resource.
- A response is an enum with `internal_error: InternalError`. Name every other failure `..._error`: the
  generator counts every variant without that suffix as success.

## Contexts

- Each folder (`access`, `organization`, `service`, `editor`, ...) imports only itself and `kernel`, and
  `kernel` imports nothing. Refer to another context's entity by its `kernel` identity.
- Add to `kernel` only when a second context needs the same value.
- `harness` is for tests, and the response rules do not apply there. Declare its files here too, and write
  them as readable Skir JSON. Give a failure that code reads a kind enum with details, and one that only
  people read a single string. Never parse failure text.

## Numbers

Write a new type without a number and a new method with `= ?`. `cargo xtask generate` fills them in, so
never pick one yourself. Fields and variants stay contiguous and ascending, with variants from 1. Renumber
them after an edit instead of leaving `removed`.

## Hand written copies of a contract

Allowed only when all three hold. Skipping an import is never a reason. Database rows in the backend are
storage, not copies.

1. It is part of an API with its own compatibility promise: the loader host API
   (`services/runtime/loader/api`) or the extension SDK (`typewriter-api`, `typewriter-contracts`).
2. It adds something the generated type cannot, such as invariants, an idiomatic Kotlin shape or a storage
   format.
3. One file per boundary converts both ways and decodes through the copy's constructors, as
   `loader/artifact/ArtifactWire.kt` does.

## Expression operations

`editor/v1/operations.yaml` declares every primitive of the portable expression language. Expressions call
them through `ExpressionNode.call`, so `expression.skir` does not change for a new one.

- Prefer a Kotlin shortcut (`services/sdk/typewriter-api/.../expression/shortcuts/`). Add a primitive only
  when no combination gives the same result, failures and item identities included, without far more work
  or a lost early exit.
- To add one: declare it, run `cargo xtask generate`, implement the Dart kernel method and, for profile
  `rule`, the Kotlin one, then add cases to `editor/v1/fixtures/operations/<group>.json`. The compilers
  and the coverage test name each missing step.
- Rules and selection predicates cannot use profile `panel` operations, which have no Kotlin kernel.
- Failures are declared there too and travel as `FailureId`. Never raise or compare a string code.
