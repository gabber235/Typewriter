---
name: typewriter-testing
description: Write, change or review Typewriter tests in services, backend, panel or xtask. Use before adding or editing a test, when judging whether a test proves anything, and when test code repeats setup a shared harness should own.
---

# Typewriter Testing

Apply the root test policy before writing or reviewing tests. Name the outcome a
player, author, operator or caller relies on. Find the harness that observes it
through a public boundary and reuse its setup.

## Choose a harness

- **Unit** — plain tests beside the code for parsing, framing, admission and timing.
- **Property** — generated inputs for invariants (see Properties).
- **Component** — `TestContext` in `backend/tests` for a real broker and database.
- **Realm** — `setup(...)` with `withSetup` for authoring, commit and publication.
- **Widget** — testkit's `pumpPanel` for keyboard, overlays, unsaved work and offline states.
- **Scenario** — the `Panel` driver in `integration_test` for journeys through panel,
  backend and Realm, including injected faults.
- **Game** — `requirement` for what only a real Minecraft client can perceive.
  See `typewriter-dev-loop` to run product and framework suites.
- **Harness** — tests beside the xtask module for CI selection, cleanup and evidence safety.
- **Scale** — seeded Realm measurement via `cargo xtask check realm-scale`. Keep full-size
  gates out of `:realm:test`.

## What to assert

- The outcome where its user sees it: the reply, the state after a reload, what the screen shows.
- A refusal by its reason, and that nothing changed.
- A count or an order only when it is the requirement itself: "never sent twice".

## What to spot

- **The assertion is weaker than the name.** The name promises a denial; the test accepts any error.
- **It checks how, not what.** Planner output, expectation lists, widget tree shape, private fields,
  call logs on a fake.
- **It cannot fail.** It reads back a value it set, or checks the type a typed function returns.
- **It echoes.** Restated constants and slugs, generated code, the language, dependency wiring.
- **It copies production.** Grants, math or acceptance rules rebuilt inside the test.
- **It depends on the environment.** A skip or a branch on an environment variable.
- **It repeats.** The same rule in several suites; one table driven suite holds them.
- **It keeps dead code alive.** No production caller; delete both.

## Example

A credentials test that accepts any error also passes on timeout. Check both the
specific denial and the absence of credentials.

```rust
assert_eq!(reply.decision, Decision::Denied(DenyReason::KeysUnavailable));
assert!(reply.user_jwt.is_none());
```

## Game requirements

- When a requirement is about what a player perceives, write it as `requirement(id, sentence) { }` in
  the module's `src/gameTest`, inside `val X by testSuite(compartment = { GameCompartment }) { }`.
- When it needs several players or a failure case, set `players = n` and
  `demonstrates = Demonstrates.FAILURE` or `EDGE_CASE`.
- Paper and the clients run in normal time. Every body makes a positive check, or it fails as
  refused: an `eventually(5.seconds) { player sees ... }` that holds, or `shouldThrow<WindowMissed>`
  (also `ClientLost`) for a framework outcome the requirement expects. A read after one check held is
  not caught, so assert every read.
- Set up the scene with `probe.*` and drive the player with its input (`typeInChat`, `press`,
  `click`, `hold`, `aimAt`, `walkTo`); each is a stimulus. A window counts only the records each
  client sent after the latest stimulus, so check right after the stimulus that causes the change.
  Input durations (`20.ticks`) are client ticks; the window's timeout is wall clock, and a timed out
  window names each missed check and what the player last saw.
- When a player must leave and come back to the same Paper, call `player.quit()` and
  `player.rejoin()`; while it is away, check only the players still on Paper (`stayer sees
  unlisted(leaver)`), since a window or input of the away player is refused.
- When something must not happen, add a broad `player.never sees anyChat()` beside a positive check
  in the same window; once the positive checks hold, it is judged up to the record answering a marker
  Paper sends that player then, so whatever Paper sent it before still counts. A window of only
  `never` checks is refused.
- When a plugin keeps state per player, it resets that state on `PlayerWipeEvent`; a leak shows up as
  an unrelated requirement failing.
- When the thing to prove is a harness flag or launch setting (a heap cap, a JVM option), write a unit
  test of the command the pool builds.

## Watch the harness

A test file may keep small local helpers that make its cases read clearly. Harness pieces (pumps,
fakes, drivers, page objects, stack setup) and any helper several files share live in the stack's
kit: panel testkit (end to end support in `integration_test/support` and, for host side journeys,
`test_driver/support`), Kotlin `testFixtures`, Rust `test_support` or `tests/support`. Test data
stays inline. A page object for one widget may have one user. Generated fixtures are imported from
the kit, never pasted as bytes or constants.

Grow the kit, not the test, when you see:

- The same setup or helper shape in several files, or a helper that hides what it sets up.
- A fake that reimplements production.
- Many narrow helpers (`createJoinCode`, `approveJoinRequest`, ...) where one general driver or
  builder would read as well.

Propose the growth to the user with the duplicated places before building it; never grow a large
harness silently, and never add one more narrow helper to the kit.

## Properties

When a rule must hold for every input, state it as a property and generate the inputs:
proptest or bolero in Rust, kotest-property in Kotlin, the seeded generator in testkit for Dart.
Fixed seeds and iteration counts keep runs deterministic. A shrunk failure becomes an example
test. Cross host rules (framing, expressions, Skir) compare hosts on one generated corpus.
