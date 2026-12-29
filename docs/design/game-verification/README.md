# Game verification

Design record of Typewriter's in game verification: requirements that prove what a player perceives in
a real Minecraft client. The harness lives in `services/playtest`; this file describes its current
model. How to write a requirement is in the testing skill (`.agents/skills/typewriter-testing`), how to
run one in the dev loop skill (`.agents/skills/typewriter-dev-loop`). The experiments that led here,
including the stepped tick model this harness replaced, are in the Git history.

## Goal

Prove what a player perceives (chat, text on screen, blocks, entities, items, the effect of real input),
never packet sequences. A game requirement covers only what goes wrong without a real client; event
timing and other logic are proven lower on the test ladder. The harness holds no Typewriter code: a
module adds what its requirements need to the game's Paper.

## The parts

| Part | Process | Role |
|---|---|---|
| Test JVM | Gradle's `gameTest` task of each module with a `src/gameTest` source set | Declares requirements in testBalloon, submits them to the pool, judges windows, decides retries |
| Pool | one per Gradle build (`GameRun` starts it, the build's end stops it) | Starts and watches Paper, the clients and their displays, runs attempts, writes the run file |
| Paper | stock Paper 26.3 with the framework plugin and each module's additions | Runs every attempt, each in a region of its own; the plugin runs probes and the wipe |
| Client | Minecraft 26.3 with the framework's Fabric mod, 3 by default (`-Pplaytest.clients`) | Draws as any client, at most 20 frames a second, perceives what each frame showed, sends real window input (XTest on its own Xvfb display on Linux) |

- Paper and the clients run in **normal time**: nothing holds or steps a tick, and no production code
  counts work for the harness.
- The **wire** is Skir (`skir-src/harness/v1/wire.skir`); the run file is `test_run.skir`. The launch
  module (`PartLimit`, `PoolProcess`) holds what the processes share about launching each other.
- A module adds to Paper with `gamePaper { pluginJars; files { }; links; environment; awaits }`: plugin
  jars, files in Paper's folder, folders from outside that are linked into it, Paper's environment, and
  the files Paper waits for before any player joins.
  `fromRun("NAME")` reads a value only the running stack knows, so the game build needs no stack. The
  pool takes the union of the additions of the suite's modules and fails before Paper starts when two
  disagree.
- **Two suites.** The framework's own modules (`services/playtest`) are the `playtest` suite and start
  no stack. Every other module is the `game` suite, which `cargo xtask e2e game` runs inside the
  stack's `game` spec: Typewriter's module (`services/runtime/engine/runtimes/paper`) adds the loader,
  the stack's config and a registration token path, and the stack's binder binds that loader as the
  engine of the stack's Realm.
- **What the game stack stores is in memory** where the machine has `/dev/shm`: the Realm's database and
  what Paper's engine stores, such as its outbox. The scenarios measure in real time, and the disk of a
  shared machine can hang for seconds. Both keep the engine and the files they always use, so a restart
  within a run finds its data. The folder belongs to one run and goes with its stack. So this suite says
  nothing about a slow disk.

## How a requirement runs

```kotlin
requirement("GROUP-1", "a line sent to the members of a group reaches each member and nobody else", players = Players.count(3)) {
    val (member, partner, outsider) = players
    probe.chat(to = listOf(member, partner), "Bank: 1")
    eventually(5.seconds) {
        member sees chat("Bank: 1")
        partner sees chat("Bank: 1")
        outsider.never sees anyChat()
    }
}
```

1. **Submit.** The test JVM sends the requirement to the pool. A claim larger than the pool is refused
   at once.
2. **One attempt at a time.** The pool runs submitted attempts one at a time, in the order they came,
   whichever test JVM sent them.
3. **Wipe.** Paper wipes each claimed player's Minecraft and Paper state, fires `PlayerWipeEvent` so
   every plugin resets its own, and moves the player into a fresh region 1024 blocks from any other.
   Each client resets its own state (keys, screens, chat draft, blends). Every requirement meets a
   player who never played; a leak shows up as an unrelated requirement failing.
4. **Stimulus.** A probe changes the world through Paper's API, or an input drives a client like a
   person (type, press, click, hold, aim, walk). Each stimulus sets the window's anchors.
5. **Window.** `eventually(timeout) { }` passes once every positive check holds, and fails with
   `WindowMissed` after its wall clock timeout, naming each missed check and what the player last saw.

`player.quit()` leaves Paper the way a person quits; `player.rejoin()` joins the same Paper again,
unwiped. A window or input of an away player is refused. Paper sends an away player no marker, so a
rejoin anchors the rejoining player at the last record its client sent before it.

Nothing the harness waits for is unbounded. Each answer a step waits for (an anchor, a probe, an
input, a quit, a rejoin) comes within 60 s, or the attempt fails with `StepUnanswered` naming the step
and what it waited for. An attempt's lease comes within 15 minutes, or the session fails as the pool
hanging. The author's Realm requests carry their contract's timeout.

A requirement that needs Typewriter content declares the pages of its book with `content = listOf(
content("key") { pages.sequencePage("join") { ... } })`. The stack publishes one immutable book per content key during a run through the
Realm authoring routes. Its condition reads the protagonist's `playtest_content` variable. An attempt
selects that content for each claimed player and waits until the game engine sees it before the
first stimulus. The wipe drains earlier work, purges the player's stored values without checking
requirements and renews the owner lifetime. A delayed submission from the previous attempt cannot restore its selection.

Content an attempt edits, including GAME-E3 and GAME-E5, stays in a private book. The attempt waits for
publication when it creates, changes or removes the book and removes any remaining copy on exit.

A body changes its content with `content.single().change()`, which writes the changed form the
declaration names (`copy.changed`) as one author edit, and takes it away with `remove()`; each returns
once the game Paper's engine applied that publication, so a stimulus after it meets the new content.
Content the body removed is not removed again.

Every engine reports the publication it runs in the observations bucket of its realm, next to what it can
produce (see [live-gameplay-and-editing.md](../live-gameplay-and-editing.md)). The author reads the
`current` review's `selected` publication and waits until the game Paper's engine reports that one; an
`empty` review selects none and waits for nothing. A later publication of another author carries the edit
too, so the author waits for the one selected by then. The stack writes the game Paper's service id to
`$STACK_GAME_ENGINE/active`, and the author's credentials let it read engine reports and no other row.

The game stack also deploys a test only extension, the game bridge (`services/testing/game-bridge`), which
reports the stored values the engine applied and wipes stored players. Only the game stack's Realm host
deploys it (`installGameExtensions`, run by xtask's game Realm host build), so no other stack or Paper runs
it, and the playtest plugin and pool stay free of Typewriter code.

## Perception and windows

A client draws as any client does, capped at 20 frames a second (one per game tick), and the end of
each drawn frame builds a **perception record** from what the frame handed over: legible text with the
HUD element that drew it, chat lines, the camera, items, watched blocks and watched entities. A record
goes out only when it changed or answers a marker, and carries a **sequence number** that only grows
per client. A probe that places a block or entity tells the client to watch it ahead of the packets
that show it.

- **Markers.** Paper sends a player's client a marker on the game connection, behind every packet it
  sent that player before, once nothing is left to send it. The client handles it on its game thread in
  order with those packets, and the record its next drawn frame sends, changed or not, answers it: that
  record shows every packet Paper sent before the marker.
- **Anchors.** Before a stimulus the attempt asks Paper for a marker to each present player, and the
  answering record is the player's anchor. A window counts only records after it, so a change the
  stimulus caused counts and one from before it never does, even when the client handled it late. An
  input's own anchor is then the last record its client sent before the input's first step.
- **`eventually`** holds once a record after the anchor shows each positive check's fact.
- **`never`** fails at the first record after the anchor that shows its fact. Each client's records
  reach the session on a connection of their own, so once the positive checks hold the window sends a
  marker to each player with a `never` check and judges that player's records up to the one answering
  it: whatever Paper sent the player before still counts. That costs one marker round trip, within the
  window's timeout; a timeout there fails naming the player. A window of only `never` checks is refused.
- Every body needs a positive check that held, or an expected framework outcome it caught
  (`shouldThrow<WindowMissed>`, `ClientLost`); otherwise it fails as refused. Input durations
  (`20.ticks`) are client ticks; window timeouts are wall clock.

## Readiness

No client joins Paper before Paper is ready: every file the suite's modules await exists. Typewriter's
module awaits the file the stack's binder (`typewriter-stack bind --as-engine`) writes once the
backend's topology reports the Paper's engine instance `Active`. That is the production signal the
loader reports for every host (`BackendHostExecutionReporter`, from the participant's phase and
health) and operators read in the panel's topology. A Paper not ready within 60 s of connecting to the
pool fails the game, naming what it still awaited. A client that reaches the pool before then waits
too.

## Retries, verdicts and lost parts

A failed attempt runs again at the end of the queue, up to 4 attempts. The verdict is `passed`,
`flaky` (a later attempt passed; blocks like a failure), `failed`, or `quarantined` (listed in
`harness/quarantine.toml`; runs once and never blocks). A refused requirement and a game that cannot
run never retry. `--repeat N` runs exactly N attempts. Kotlin writes the verdict into the run file and
xtask gates on it.

The run file lists every part with how it ended: ran to the end, or lost with a cause. A lost client
fails its attempt, which retries on a new client. A lost Paper or pool stops the run: the attempts it
held are interrupted, the cases still waiting never run, and xtask fails the run once, naming the part,
its cause and its log. The run file is rewritten after every attempt, so a crash leaves the finished
cases; its `end` says whether the run completed, was cut short, or could not run.

## The smoke set

The suites keep one requirement per thing a player can see or do: typed chat (`CHAT-1`), a typed
command (`CMD-1`), tab suggestions (`TAB-1`), group chat (`GROUP-1`), an entity drawn (`SEEN-1`), an
entity hurt (`ENTITY-1`), a block broken (`BREAK-1`), an inventory click (`INV-1`), the hotbar wheel
(`HOTBAR-1`), the sneak key (`MOVE-1`), input right after a far teleport (`PROBE-2`), a quit seen by
another player (`QUIT-1`), a wipe between attempts (`WIPE-INVENTORY`, `TOAST-1`), a requirement from a
second module (`SIBLING-1`), and `GAME-1`, a player on the Paper running Typewriter against the stack
who breaks a block and sees it go. Event entries began with five: a join trigger's linked message with a
computed formula (`GAME-E1`), a cancelled block break that stays and shows its message (`GAME-E2`),
a chat event entry whose condition reads the line (`GAME-E4`), a cancelable entry republished to no
longer cancel that lets the block break without a restart (`GAME-E3`), and an interval entry whose
message repeats while published and stops once removed (`GAME-E5`).
A rich message reaches the client with its tags read and a tag inside a value shown as text (`GAME-T1`).
Later requirements cover more events (`GAME-E6`, `GAME-S`), places and effects (`GAME-P`), inventories (`GAME-I`),
the ferry example (`GAME-F`), server reports (`GAME-K`), panel actions (`GAME-D`) and live values (`LIVE-1`, `LIVE-2`).

## What moved down the ladder

- **Sessions.** The game requirements that read the Realm's session state became unit tests: the
  session keeper's join, rejoin and move cases (`SessionKeeperTest`) and the Paper listener that turns
  joins and quits into sessions (`SessionListenerTest`).
- **Client loss and quit.** How the pool treats a client that leaves without a quit, a quit that
  races the end of its attempt and a rejoin seen leaving moved to the pool's `AwayTest`; the
  framework's refusals of an away player to its own `AwayTest`.
- **Event timing.** That chains start at the tick end and a trigger loop runs one hop per tick
  (formerly `GAME-H1` and the loop safety check) are `ChainsTest` and `EventRuntimeTest`; the
  check that the engine called its handlers in order (`C1`) proved no player outcome and went.
- **Tick spacing.** That an interval comes due one whole interval after the tick its demand opened,
  then every interval (formerly `GAME-E5`'s cadence), is `TickScheduleTest`; the game keeps only that
  the message repeats and stops. The former `GAME-F1` (content runs when the body begins; the id now belongs to the ferry example) went: the applied
  publication wait (`RemoteObservationTest`) and every event requirement's first window prove it.
- **Launch settings** (heap caps, JVM options) are unit tests of the command the pool builds.

## Measured facts

What the experiments found and the harness still relies on:

- **Graphics preset.** `options.txt` pins `custom`, because the default preset raises the render distance
  from 2 to 3 at start and every move then waits for 81 chunks.
- **Quitting.** Use `disconnectFromWorld`. `disconnectWithProgressScreen` leaves the connection open, and
  Paper keeps a ghost player for 30 seconds.
- **Mouse.** While the game holds the mouse, moves must be relative. An absolute move turned the view
  straight down and walked the player off the world.
- **Typing.** One key per tick, because Paper answers suggestions on several threads and can return an old
  answer last.
- **Mining.** It is 5 times slower until the server sees the player on the ground, a few ticks after a
  teleport. Paper times a break by the wall clock, while a hold counts client ticks.
- **Regions.** At 16 blocks apart players perceived each other's entities, sounds and particles. At 1024
  nothing leaked.
- **Renderer.** On a virtual display outside devenv the client fell back from OpenGL to Vulkan without
  saying so. The harness does not check which one it got, so keep both software drivers.
- **Screenshots never decide a requirement.** One failed over 29 of 409,920 pixels.

## Obligations on Typewriter

| Obligation | Owner |
|---|---|
| The realm purges every stored value of a subject in one operation | [stored-data.md](../stored-data.md#purging-a-subject) |
| The Paper engine clears its live state and asks for the purge on `PlayerWipeEvent` | [live-data.md](../live-data.md#wiping-a-protagonist) |
| The loader reports each host's engine phase and health, which the topology shows as `Active` | `BackendArtifactHostAssignmentSource.kt` |

## Decisions

- 2026-11-06: requirements share a pool of warm clients, so group behaviour is testable.
- 2026-11-07: each requirement gets a full wipe of its player instead of a fresh identity.
- 2026-11-07: a failed requirement retries later, and a pass after a failure is flaky.
- 2026-12-12: the harness runs in normal time. Stepped ticks, the work ledger and its production
  hooks, restarts, own Papers, coverage, clips and state checks served exact tick timing at a cost of
  about 29k lines, forced production code to count its work and hold ticks, and blocked the event
  core. The harness keeps the real client, probes on one warm Paper, quit and rejoin, and a smoke set.
- 2026-12-12: readiness comes from the backend topology's engine state, not from a test only plugin.
