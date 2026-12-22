# Skir contracts

- Write a new type without a number and a new method with `= ?`. `cargo xtask generate` fills them in. After
  an edit, renumber fields and variants so they stay contiguous, and never leave `removed`.
- A response is an enum with `internal_error: InternalError`. End every other failure in `_error`, because
  the generator counts any other variant as success.
- Keep read and write shapes apart. Leave splitting, transfer IDs and size limits to the transport.
- Refer to another context's entity by its `kernel` identity. Add to `kernel` only when a second context
  needs the same value.
- Use generated types directly. Only the loader host API and the extension SDK may keep a hand written copy,
  when it adds something the generated type cannot. Convert it in one file, both ways.
- Prefer a Kotlin shortcut over a new primitive in `editor/v1/operations.yaml`. Add a primitive only when no
  combination gives the same result without far more work.
- Never parse failure text or compare failure codes as strings.
- `harness` is for tests, and the response rules do not apply there.
