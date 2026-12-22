---
name: typewriter-testing
description: Chooses the right harness for a Typewriter test and shows what makes a test prove something. Use before writing, changing or reviewing a test in services, backend, panel or xtask, including game tests, and when several tests repeat the same setup.
---

# Typewriter testing

Name the outcome a player, author, operator or caller relies on. Then pick the lowest harness that can see
it from the outside.

## Choose a harness

| Harness | Use it for |
|---|---|
| Unit, beside the code | Parsing, framing, admission, timing |
| Property | A rule that holds for every input |
| Component, `TestContext` in `backend/tests` | A real broker and database |
| Realm, `setup(...)` with `withSetup` | Authoring, commit and publication |
| Widget, `pumpPanel` from the testkit | Keyboard, overlays, unsaved work, offline |
| Scenario, `Panel` driver in `integration_test` | A journey through panel, backend and Realm, with faults |
| Game, `requirement` in `src/gameTest` | What only a real Minecraft client can see. Read [game-tests.md](game-tests.md) first |
| Beside the xtask module | CI selection, cleanup, what evidence may show |
| `cargo xtask check realm-scale` | Size and speed of a large Realm. Keep these out of `:realm:test` |

For a property, use proptest or bolero in Rust, kotest-property in Kotlin and the testkit's seeded
generator in Dart, with a fixed seed and count. Turn a shrunk failure into an example test. Rules that hold
in several languages compare them on one generated set of inputs.

## Assert the outcome

- Check what the user sees: the reply, the state after a reload, what is on screen.
- Check a refusal by its reason, and that nothing changed.
- Check a count or order only when that is the requirement, such as "never sent twice".

This credentials test would also pass on a timeout if it accepted any error:

```rust
assert_eq!(reply.decision, Decision::Denied(DenyReason::KeysUnavailable));
assert!(reply.user_jwt.is_none());
```

## Tests that prove nothing

- **Weaker than its name.** It promises a denial and accepts any error.
- **Checks how, not what.** Planner output, widget tree shape, private fields, calls on a fake.
- **Cannot fail.** It reads back a value it set, or checks a type the compiler already checks.
- **Echoes.** It repeats constants, generated code or dependency wiring.
- **Copies production.** Grants, maths or rules are rebuilt inside the test.
- **Depends on the machine.** It skips or branches on an environment variable.
- **Repeats.** Several suites prove the same rule. Keep one table driven test.
- **Keeps dead code alive.** Nothing in production calls it. Delete both.

## Shared setup

Small helpers that make one file readable stay in that file, and test data stays inline. What several files
share belongs in the kit: the panel testkit, Kotlin `testFixtures`, or Rust `test_support` and
`tests/support`. Panel end to end support lives in `integration_test/support` and `test_driver/support`.
Import generated fixtures, never paste them.

Repeated setup, a fake that rebuilds production, or a row of narrow helpers (`createJoinCode`,
`approveJoinRequest`) means the kit needs one general driver or builder. Show the user the duplicated
places and propose it before building it. Never add one more narrow helper.
