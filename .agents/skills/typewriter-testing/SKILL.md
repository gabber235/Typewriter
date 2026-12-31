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
| Size and speed of a large Realm | The Realm's scale tests, which only the night runs |

A test over 2 seconds runs only at night. Give a long search a short form too: `cases` or
`search` of the Kotlin test kit, or `TYPEWRITER_CASES` (`short`, `full`) in the panel.

## Traps

- A test that promises a refusal must check its reason and that nothing changed. Accepting any error also
  passes on a timeout.
- Do not rebuild rules inside a test, or repeat constants and generated code.
- When only tests call the code, delete both.
- `restoreFixture` restores the stack before each panel scenario. Never clean up for the next one. Restore a
  new kind of shared state there.
- When several files need the same setup, propose one general driver for the shared kit to the user. Never
  add another narrow helper such as `createJoinCode`.

## Game tests

- Check right after the action. A window counts only what the client sent after the latest probe or input.
- Assert every value you read.
- A long chat line is drawn as several texts, so match a short part, above all with `never`.
- A block hidden behind another one still counts as seen.
- When an unrelated requirement fails, suspect state a plugin did not reset on `PlayerWipeEvent`.
- Test a launch setting with a unit test of the command the pool builds.
