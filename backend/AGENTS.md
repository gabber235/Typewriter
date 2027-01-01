# Backend

- Validate, change and return in one SurrealQL transaction where possible, instead of several queries
  joined by Rust. Rust checks only that record identifiers belong to the expected tables.
- Run every mutation through `wasmcloud_utils::database::transaction_query!` or
  `transaction_query_file!`, which retry conflicts, with explicit `BEGIN TRANSACTION` and
  `COMMIT TRANSACTION`.
- Bind whole `RecordId` values. Never rebuild one with `type::record`.
- Return a domain error with `THROW` and `skir_domain_result!`. Use `skir_transaction_outcome!` only when the
  outcome carries data the database computed.
- Never write a NATS subject that crosses the bridge by hand. Declare the flow in
  `services/protocol/transport-routes.yaml`. The panel's `cloud.to` is the backend's `typewriter.from`, so
  different names on both sides are correct.
- For repeated declarations, extend the macros in `wasmcloud_utils` instead of adding a new family.
