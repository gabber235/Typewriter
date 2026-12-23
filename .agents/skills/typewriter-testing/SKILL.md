---
name: typewriter-testing
description: Chooses the harness for a Typewriter test and names the traps of each. Use before writing, changing or reviewing a test in services, backend, panel or xtask, including game tests.
---

# Typewriter testing

| To prove | Use |
|---|---|
| A rule for every input | proptest or bolero, kotest-property, or the panel testkit's generator, with a fixed seed |
| Behaviour with a real broker and database | `TestContext` in `backend/tests` |
| Authoring, commit and publication | `setup(...)` with `withSetup` in the realm |
| Keyboard, overlays, unsaved work, offline | `pumpPanel` from the panel testkit |
| A journey through panel, backend and Realm | The `Panel` driver in `panel/integration_test` |
| What only a real Minecraft client can see | `requirement` in the module's `src/gameTest` |
| Size and speed of a large Realm | `cargo xtask check realm-scale`, never `:realm:test` |

## Traps

- A test that promises a refusal must check its reason and that nothing changed. Accepting any error also
  passes on a timeout.
- Do not rebuild grants, maths or rules inside a test, or repeat constants and generated code.
- When only tests call the code, delete the code and its tests.
- A panel scenario starts from the stack's fixture, which `restoreFixture` restores before each one. Never
  clean up for the next scenario or rely on the one before. When a scenario changes a new kind of shared
  state, restore that there.
- When several files need the same setup, show the user the places and propose one general driver or builder
  for the shared kit. Never add another narrow helper such as `createJoinCode`.

## Game tests

- Check right after the action that causes the change. A window counts only what the client sent after the
  latest probe or input.
- Assert every value you read. The framework does not notice an unused read.
- A long chat line is drawn as several texts, so match a short part. With `never`, a long text passes
  wrongly.
- A block hidden behind another one still counts as seen.
- When an unrelated requirement fails, suspect state a plugin did not reset on `PlayerWipeEvent`.
- Test a launch setting with a unit test of the command the pool builds.
