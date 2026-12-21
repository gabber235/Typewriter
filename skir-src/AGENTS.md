# Skir contracts

Define values exchanged across processes or languages here, including portable
expressions, presentations and catalogs interpreted by Kotlin and Dart. Use generated
types directly. Keep each context in its existing `v1/` folder. Product contexts are
`kernel`, `access`, `organization`, `service` and `editor`. Reserve `harness` for tests.

## Product contracts

- Model durable concepts independently of routes, storage, indexes and generated code.
  Describe complete results. Transport adapters own chunking, transfer IDs and limits.
- Separate queries for state, commands for mutation intent and events for completed
  changes. Keep read and write shapes separate. Use references, summaries or focused
  payloads when callers need only part of a resource.
- Every request response is an enum with `internal_error: InternalError`. Give every typed
  failure an `_error` suffix. `services/protocol/skir-gen` treats all other variants as success.

## Harness

- `test_run.skir` defines the run file runners write for xtask. `wire.skir` defines the
  game framework, pool, Paper plugin and client mod messages.
- Declare structured harness files here and write readable Skir JSON. Product response
  rules do not apply. Use a kind enum plus detail for machine-readable failures and one
  string for human-only errors. Never parse failure text.

## Imports between contexts

- A context imports only its own files and `kernel`. `kernel` imports nothing.
- `kernel` holds identities (`RecordId`, `ResourceId`), primitive values (`Color`, `Duration`,
  `Icon`) and failure markers (`InternalError`, `InvalidRecordIdError`). Add to it only when a
  second context needs the same value.
- Contexts refer to each other's entities by a kernel identity, never by importing another
  context's declarations.

## Host API mirrors

A hand written type that mirrors a contract is allowed only when all three hold:

1. It belongs to an in-process API with its own compatibility promise: the loader host API
   (`services/runtime/loader/api`, `hostApi = "^1"`) or the extension SDK (`typewriter-api`,
   `typewriter-contracts`).
2. It adds something the generated type cannot: invariants, an idiomatic Kotlin shape, or a
   host storage format.
3. One translation file per boundary converts both ways, and decoding goes through the
   mirror's constructors (`loader/artifact/ArtifactWire.kt`).

Never mirror inside one deployable just to avoid importing `skirout`. Backend database row
structs are storage adapters, not mirrors.

## Known exceptions

- `kernel/v1/record_id.skir`: `RecordId` keeps SurrealDB's key shapes (number, uuid, array,
  object) although every producer uses a string key.
- `editor/v1/type_catalog.skir`: `TypeDefinition` is also a write shape in `set_types`, a create's
  record and `OperationResourceUpsert.content` (resource_operations.skir). When Kotlin code
  resolves a stored or staged declaration as a type, it goes through `CheckedCatalog.withContent`,
  which validates each declaration it reaches.

## Numbering

Write new types without numbers and new methods with `= ?`. Run `cargo xtask generate`
to derive declaration and method IDs from context, byte-sorted filename and declaration
order, and to check imports. Never assign those IDs by hand. Keep field and variant
numbers contiguous and ascending. Variants start at 1. Renumber after edits without
`removed` placeholders.

## Portable expression operations

`editor/v1/operations.yaml` declares every primitive of the portable expression language: signature, profile, failures and item identities. Expressions call them through `ExpressionNode.call`; `expression.skir` does not change for a new operation.

- Prefer a Kotlin shortcut (`services/sdk/typewriter-api/.../expression/shortcuts/`) over a new primitive. A primitive is only justified when no composition of primitives gives the same result (missing data, failures and list item identities included) without asymptotically more work or a lost early exit.
- Adding a primitive: declare it, run `cargo xtask generate`, implement the generated Kotlin kernel method (profile `rule` only) and the Dart kernel method, then add cases to `editor/v1/fixtures/operations/<group>.json`. The compilers and the coverage test point at each missing step.
- Profile `panel` operations (localized formatting, time zones, resource reads) have no Kotlin kernel; rules and selection predicates cannot use them.
- Failures are declared in the manifest and travel as `FailureId`; never raise or compare string codes.
