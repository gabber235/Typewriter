# Backend

## Macros

- Prefer ordinary functions or traits when equally clear. For repeated declarations,
  extend `wasmcloud_utils` query, response and identifier macros. Shared procedural
  macros live in `wasmcloud-utils-macros`. Skir generates response classification.
- Keep expansions deterministic and inspectable. Make types, ownership, control flow
  and effects clear at the call site. Report invalid inputs at their source. Compile
  representative callers and cover behaviour and diagnostics in the macro tests.

## NATS subject translation

- Panel → wasmCloud request: panel and permission code uses `cloud.to...`; backend subscriptions and handlers receive same flow as `typewriter.from...`.
- wasmCloud → panel event: backend publishers use `typewriter.to...`; panel listeners and subscribe permissions receive same flow as `cloud.from...`.
- `services/protocol/transport-routes.yaml` declares each flow once (a role caller and a component server); the generator derives both prefixes. Do not write bridged subjects by hand.

## SurrealDB query design

- Bind complete record identifiers as `surrealdb_component_sdk::RecordId` values. Do not pass record keys and reconstruct records with `type::record` inside SurrealQL.
- In backend components, validate only that incoming record identifiers belong to the expected tables. Keep domain validation and mutation logic in one SurrealQL transaction whenever possible.
- Prefer one cohesive database query over multiple small queries with coordinating Rust logic. Extra database round trips and application side coordination are slower and can weaken transactional guarantees.
- Use `skir_domain_result!` when a transaction uses `THROW` to return a domain slug without database computed payload data.
- Use a Serde internally tagged outcome enum with `skir_transaction_outcome!` when a transaction returns precise database computed success or error payloads.
- Execute every mutation through `wasmcloud_utils::database::retrying_transaction` with explicit `BEGIN TRANSACTION` and `COMMIT TRANSACTION` boundaries.
