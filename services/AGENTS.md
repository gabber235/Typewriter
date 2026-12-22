# Kotlin services

- Use context parameters, `context(name: Type)`, for scoped capabilities such as authored reads, edits and
  telemetry. Pass the inputs of an operation as normal parameters, and give a lasting dependency an owner
  with a lifecycle.
- For typed APIs or repeated wiring, extend the processors in `sdk/typewriter-codegen` instead of adding one.
  Report an error at the declaration that caused it, and test the rejected input with its message.
