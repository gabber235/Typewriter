# Backend

Rust components on wasmCloud, with SurrealDB for storage and NATS for messages. Check with
`cargo xtask check backend components`. `cargo xtask components <fixture>` runs one component fixture.

## Database

- Where possible, write one SurrealQL transaction that validates, changes and returns the result. Several small queries
  joined by Rust are slower and lose the transaction's guarantees. Rust checks only that incoming record
  identifiers belong to the expected tables.
- Run every mutation through `wasmcloud_utils::database::retrying_transaction`, with explicit
  `BEGIN TRANSACTION` and `COMMIT TRANSACTION`.
- Bind whole `surrealdb_component_sdk::RecordId` values. Never pass a key and rebuild the record with
  `type::record`.
- Return a domain error with `THROW` and `skir_domain_result!`. When the outcome carries data the database
  computed, return a Serde internally tagged enum with `skir_transaction_outcome!`.

## NATS subjects

Declare each flow once in `services/protocol/transport-routes.yaml`. The generator makes both sides, so
never write a bridged subject by hand. The two sides name the same flow differently:

| Flow | Panel and its permissions | Backend |
|---|---|---|
| Panel asks the backend | `cloud.to...` | `typewriter.from...` |
| Backend tells the panel | `cloud.from...` | `typewriter.to...` |

## Macros

Prefer a function or trait when it reads as clearly. For repeated declarations, extend the query, response
and identifier macros in `wasmcloud_utils` (procedural ones live in `wasmcloud-utils-macros`) instead of
adding a new family. The call site must still show types, ownership, control flow and effects, and a wrong
input must be reported where it was written. Cover both the behaviour and the error message.
