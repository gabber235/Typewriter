# Game tests

A game test proves what a player perceives, with real Minecraft clients on a real Paper server in normal
time. Run them with `cargo xtask e2e game --only <ID>`.

Write `requirement(id, sentence) { }` in the module's `src/gameTest`, inside
`val X by testSuite(compartment = { GameCompartment }) { }`. Set `players = Players.count(n)` for more
players, and `demonstrates = Demonstrates.FAILURE` or `EDGE_CASE` when it shows one.

## Act, then check

- Set the scene with `probe.*`. Drive the player with its input: `typeInChat`, `press`, `click`, `hold`,
  `aimAt`, `walkTo`. Each of these is a stimulus.
- Check right after the stimulus that causes the change: `eventually(5.seconds) { player sees ... }`. It
  counts only what each client sent after the latest stimulus.
- Input durations such as `20.ticks` are client ticks. The timeout of a check is real time.
- A failed check names what was missing and what the player last saw.

## What the framework refuses

- **No positive check.** Every body needs an `eventually` that holds, or `shouldThrow<WindowMissed>` (or
  `ClientLost`) when that is the requirement. Assert every value you read, since an unused read after a
  check is not caught.
- **Only `never` checks.** Put `player.never sees anyChat()` beside a positive check in the same window. It
  covers everything Paper sent up to the moment the positive checks held.
- **Input or checks for a player who is away.** Use `player.quit()` and `player.rejoin()`, and meanwhile
  check only those who stayed: `stayer sees unlisted(leaver)`.

## Know the limits

- State a plugin keeps per player must be reset on `PlayerWipeEvent`. A leak shows up as an unrelated
  requirement failing.
- The client draws a long chat line as several texts, so `chat("...")` cannot find words across the wrap.
  Match a short part, above all with `never`, which would pass wrongly.
- A block hidden behind another one still counts as seen.
- Prove a harness flag or launch setting with a unit test of the command the pool builds.
