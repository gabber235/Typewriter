# Node 7 · Time, requirements and the standard library

**Approved 2026-12-22 · baseline dcc8c195c65, including #630.** It replaces the earlier
variable reactions. The other records point here for time, requirements and the library.

## The experience

A creator builds a smithy. Each player gets one free order each local day. A paid order
draws from their purse. The forge takes ten minutes and finishes even when Paper is down.
A player returning tomorrow sees the finished work and can claim it. Every part is useful
on its own. Search for *cooldown* and find the general time range with this example.
Search for *finish later* and find how to schedule a stored change. Neither needs Kotlin.

- **Agreed direction.** Retire the proposed Reaction, OnWrite, AfterWrite, Every and
  ReactionScope. Use the existing seven primitives. Validate the final whole variable
  against its previous value, including nested edits. Prefer one general TimeRange.
- **Approved with this plan.** The concrete library below, deadlines read from stored values,
  durable stored handlers for authored events, the default and removal policies, and
  the PR boundaries. Names in examples are target formula spellings.
- **Pay for evidence of a need.** Start with a creator's shortest working expression.
  Core owns language, storage and delivery guarantees. Basic supplies reusable types,
  functions and entries. Server rules belong in definitions, books or specialist
  extensions. Ship a convenient implementation when it saves repeated work across
  unrelated stories. Retire a second route once its distinct guarantees have a home.

### A creator's walkthrough

Declare a purse with default 0 and requirement `value >= 0` with the message “Insufficient funds”.
Declare Order(period, stage), initially an empty epoch range and Idle. Use a last
free day (initially null) and a count of claimed goods (initially zero). Key all four
variables by player. Set a positive price. Define freeToday(last, date) as
`last == null || (last ?: date) < date`, since a formula does not remember that
`last` was compared with null. Refusal follows the normal refused link or message.
No charge, deadline or allowance survives a refused order.

```kotlin
// Start order · Changes
require(order.stage == Idle, "The forge is busy")
if (freeToday(lastFreeDay, today)) lastFreeDay = today else purse -= price
order = Order(TimeRange(now, now + 10.minutes), Forging)
```

In **Deadline Event**, choose order and enter
`if (value.stage == Forging) value.period.end else null`. The editor shows the
bound player and the next instant for a sample. Its Changes field contains one line.

```kotlin
order = Order(order.period, Ready)
```

The deadline is part of the order. The creator never has to keep a timer in sync.
Assigning a later end postpones the job. Returning to Idle cancels it. Changing the
price or the duration in Start affects new orders only. In the smith's dialogue show
`order.period.remaining.compact()` while forging, “Finishing” if overdue, and
“Collect” when Ready. The claim requires Ready, increments claimed goods and returns
the order to Idle together. Only one competing claim succeeds. The demonstration
uses a stored reward. Minecraft item delivery is a separate live effect.

For a simple cooldown, omit the event and just check `now >= nextUse` in the action.
For a best score use `score += points` then `best = max(best, score)` in those same Changes.
A level computed as `xp / 100` belongs in a definition.
For stamina, define a record of amount and timestamp and a function computing the
capped amount from elapsed time. Preserve fractional recharge when spending. For a
daily allowance compare local dates. None needs per-player ticks or a midnight scan.

### Is everything a formula event?

| Creator needs | Use | What happens while nobody watches |
| --- | --- | --- |
| Is the shop open? | Read a formula | Compute on demand |
| Play a sound when it opens | Watched Boolean transition (8) | Missed sounds stay missed |
| Record each crossing of 100 reputation | Stored change with old and new values | Both 99→101 and 101→99 survive a gap |
| Finish the order at noon | Deadline and stored rule | One outstanding occurrence survives restart |
| Rotate a shared offer each Sunday | Recurring schedule and stored rule | Catch up once using the latest missed slot |

Watching `now >= noon` starts true after a restart. It cannot tell whether the job already
ran. A watched balance may be 99 before and after a gap. A tick interval follows server
ticks. Keep these delivery differences explicit. Reuse condition and Changes editors
across them. Adding a live listener must never alter whether a stored change happens.

## What is already there

- [CollectionFormulas](../../services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/formula/stdlib/CollectionFormulas.kt)
  supplies map, filter, count, any, all, sumOf, fold and distinct. [Operations](../../services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/stored/Operations.kt)
  includes raiseTo and lowerTo in Kotlin. Verify actual formula completion before adding providers.
- [WriteEvaluation](../../services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/stored/WriteEvaluation.kt)
  keeps the original read and last proposal per place. [StoredRoutes](../../services/runtime/realm/src/main/kotlin/com/typewritermc/realm/routes/StoredRoutes.kt)
  samples a Java clock for each attempt of a write. That is evaluation time, not database commit time.
  The interpreter represents Instant and Duration with Kotlin time types.
- [Source and Sink](../../services/sdk/typewriter-api/src/main/kotlin/com/typewritermc/events/Source.kt)
  serve engine demand.
  [RealmStoredHandlers](../../services/runtime/realm/src/main/kotlin/com/typewritermc/realm/storage/RealmStoredHandlers.kt)
  accepts declared Kotlin storage and skips content declarations. [StoredRepository](../../services/runtime/realm/src/main/kotlin/com/typewritermc/realm/storage/StoredRepository.kt)
  already journals differences, validates optimistic reads and lifetimes, and commits
  returned writes with completion tokens. [StoredDeadlines](../../services/runtime/realm/src/main/kotlin/com/typewritermc/realm/storage/StoredDeadlines.kt)
  keeps the deadline index since 7g.

- [Changes checker](../../services/runtime/formula/src/main/kotlin/com/typewritermc/formula/check/Changes.kt)
  currently accepts a writable ResourceRead as the assignment target. Use typed
  reconstruction of the containing record for nested field edits, including in the
  editor. Do not assume arbitrary writable paths or generated copy functions exist.
  Check root replacement in Changes and Kotlin, including a transaction which
  reconstructs the same record twice. Defer direct nested assignment syntax.
  The accepted [variable with fields](stored-data.md#variables) needs it, since
  `club.bank += 50` writes one field. That is built and not merged.
- Reuse the common [ledger](../../services/runtime/formula/src/main/kotlin/com/typewritermc/formula/execution/StoredEvaluation.kt)
  for prediction and realm execution. Preserve ordinary assignment syntax.
  Keep Kotlin raiseTo and lowerTo as SDK conveniences. Formula max and min from 7a
  express those updates without a new kind of writable statement.

## Contracts across slices

### One variable, one final check

On a variable, offer an ordered list of requirements, each a condition with an optional
refusal message, using existing require semantics. Only value, previous, literals,
pure deterministic providers and pure definitions over those inputs are in scope.
Accepted on 2026-12-27, built and not merged: the keys and other stored variables join them, see
[requirements](stored-data.md#requirements).
Reject hidden mutable or live reads, writes, clock and random transitively at check time.
Use the same checker for an unsaved edit and publication. Keep transaction-local
require at its written position for rules like “can afford the price before a rebate”.

- After the body, visit each touched content place once in first-write order, even
  if its final value equals the original. Each is already a whole row. Reuse expected
  for previous and changes for value. A field edit produces one replacement record.
  Check requirements in display order. First failure discards every proposal before
  it can influence a following write. Retry conflicts against the new previous value.
- Use the published default for absence on either side. Check defaults with both
  inputs equal at publication. Ordinary clear validates a return to default.
  `value >= previous` therefore prevents clearing earned XP. Forget and owner
  retirement end the lifetime and bypass gameplay requirements. An administrative reset
  checks them (decided 2026-12-29, built and not merged), see
  [resetting a player](stored-data.md#resetting-a-player).
  Publishing stricter rules leaves old rows readable. Validate the next write, allow
  repair, and explain this in the editor. No silent mass rewrite.
- Put related values in one GuildFinances record. `value.balance >= -value.creditLimit`
  catches a limit edit too. Apply the same rule to every writer, including Kotlin and
  stored handlers. Carry guard discovery through called fields and variable arguments.
  Wait before advancing dependent links even if a branch skipped the guard in prediction.
  When the set of writable variables is unknown, wait conservatively. Recheck with the
  current publication on the realm. A newly added guard can correct an old prediction,
  never undo a world effect already emitted. Preserve decision replay and refusal links.

### Time and the library

Use ordinary catalog values and providers. Check signatures, autocomplete, diagnostics,
serialization and budget accounting in the existing pipeline. Reuse the scalar wire
forms, convert explicitly at the Java clock boundary and reject overflow or nonfinite
values. Each item below is in scope unless marked later.

| Home | Surface and semantics |
| --- | --- |
| Core time | Injected now, seconds/minutes/hours/days, instant ± duration, instant difference, comparison, duration arithmetic, totalSeconds. A day here is 24 hours. Capture once per evaluation attempt. Prediction uses engine time, each fresh realm attempt samples again, a decided duplicate never evaluates again. Track clock reads through definitions. |
| Core calendar | Shared UTC default with explicit IANA zone override in content. today, local date, hour, dayOfWeek, month, tomorrow, startOfWeek (Monday), startOfMonth, next local midnight. Never use host defaults. Serialize zone IDs and dates as catalog values. |
| Basic presentation | Compact and long durations, total minutes plus padded seconds for countdowns, date/time formatting with explicit zone and deterministic locale. Reject invalid patterns with field diagnostics. |
| Basic TimeRange | Immutable start inclusive, end exclusive. Reject reversed bounds. Empty range is never active. started, active, ended, duration, clamped elapsed and remaining, progress from 0 to 1 (step at an empty range). Only clock-dependent members request now. |
| Core numbers and changes | min, max, clamp, abs, floor, ceil, round, normalized clamped progress and lerp. Reuse comparisons and ranges. Reject inverted bounds and zero-width numeric normalization. Use max and min on the effective value including the default. |
| Core lists | Fill gaps for take, takeLast, drop, minByOrNull, maxByOrNull, sortedBy and sortedDescending. Stable ties, first extremum, empty selection returns null. Bound work and allocations with existing formula limits. |
| Core choices | Bounded integer random (inclusive endpoints), chance (0…1), randomOrNull, shuffled, sample without replacement, weightedRandomOrNull by positive integer weight with replacement across calls. Zero or negative weights excluded, checked wide total, no eligible item yields null. Negative sample size fails, oversize takes all. |

Use the [formula run and place model](formula-language.md#time-and-randomness).
One specified repeatable stream per evaluation using a stable run ID and portable field
location including item IDs. Calls advance the stream. Re-evaluation restarts it. Give
Kotlin transaction code the same source. Allocate the submission identity before
prediction and retain it through the outbox, conflicts and recovery. Distinguish
event, chain, member and durable occurrence IDs, including each scheduled key and slot.
Remote handlers get the event ID that 9a carries. Use stable ordering for
unordered candidates. No randomness in requirements. Warn for constant rolls, show the
actual preview. No host RNG, hash iteration order or rerolls caused by retries.

First ship random in writes (7e) and stored occurrences (7f to 7i). Split chain and
candidate identity into 7j. Implement the seed record and local occurrence ID there,
then replace both Basic gates' private RNG and selection code. Keep one visual entry
with an explicit distinct or weighted draw, preserving changes and refused links,
repeat multiplicity, zero eligible outcomes and existing chain merging. A set of
links alone cannot express repeated draws. Keep one tested selection implementation
for data and links. Retire both old types with their callers. Node 8 adds watch
subject seeds and 11 adds member seeds. Rolls use the occurrence IDs that 9a carries.

### Durable occurrences

Use ordinary event entries with different sources. The panel shows which fields run
on the realm and which require a live player. Connecting a link never moves a write.

1. **Variable Event.** Built, see [stored-data.md](stored-data.md#reacting-to-a-variable).
   A derived answer belongs in a definition. Keep atomic invariants in the
   originating Changes.
2. **Deadline Event.** Built, see [stored-data.md](stored-data.md#waiting-for-a-moment-in-a-variable).
   Select a variable and a pure expression from its value to
   an optional Instant. Apply the same deterministic restrictions as requirements,
   with value alone. No row or a null result means no deadline. The final row write
   updates its deadline atomically. Reject projection errors before committing.
   One event per subscription, key tuple and distinct active instant. Keep the same
   arm across unrelated edits. Changing the instant replaces it. Clearing and later
   restoring the same instant creates a new arm. Event Changes may update their
   own source to disarm it. Reject an attempt by an elapsed handler to rearm itself
   immediately at another past instant. Reject cross-event cycles capable of
   repeatedly scheduling immediate work. An ordinary past deadline fires promptly.
   Built as a refusal when the cycle closes, because stages that hand an order to each
   other are fine while each waits for its time. Work carries the deadlines that led to
   it since one was last armed for a future instant, each at most once. A write that arms
   one of those for an instant that has passed is refused, also when that instant is `now`.
3. **Calendar Event.** Built, see [stored-data.md](stored-data.md#running-on-a-schedule).
   A published keyless subscription supplies the recurrence.
   No implicit loop over players. Use keyed deadlines for independent jobs.

**Live links.** Built in 7f for the Variable Event: a `StoredOutcome` on the existing
follow tells the engine of the player what came of each occurrence. It names the entry,
the change and the player, and carries no publication or lifetime. An engine on another
publication, or a player who reset since, can still start its links. A deadline of a
player reports the same way. What belongs to no player, such as a calendar moment, is
stored as a start that one server takes, see [which server](stored-data.md#which-server)
(built, not merged). A formula watch in 8 covers current observed values, including
live inputs. It cannot replace the original pair. Durable conditions and Changes
cannot use player-only inputs. Keep those on live links. No delivery promise for
absent players. Store owed results for later presentation.

For Kotlin, use an ordinary keyed stored deadline (provisional `Due`) and a typed
`Elapsed<D>` rule returning a portable Write or GuardedWrite. A creator's Deadline Event
reads the existing variable directly. Only the Kotlin case stores a separate Due
record. Both use the same deadline index, admission and completion tokens. Keep
the scheduled instant and occurrence ID with the work. The handler reads the row when
it runs (7g): a row that changed without moving its end is still the same job, and
one that moved it has already cancelled the work. Use existing resource IDs, ValueLocation,
stored keys and owner lifetimes. No new BoundPath identity is required for a top-level
subscription. Defer general path identity to its first proven nested consumer.

**Realm source.** Reuse subscription discovery and rule binding. Time is driven by
the realm even with no engine or current observations. The live Sink cannot acknowledge
durable work. Implement time admission beside stored maintenance. Index by due instant
and stable key, update the index with the row, and scan
bounded overdue pages. The realm looks once a second (7g), which needs no wake for
an earlier insertion. Seconds precision, fair turns with
other work, no per-owner coroutine or full-table poll. Future work never holds a drain.

**Winning the race.** The source keeps an internal arm token per subscription and
key: the number of the commit that asked for it. This is runtime metadata, never an
extra creator field. In a transaction verify the current arm, due time
and lifetimes, mark it admitted and enqueue its work.
Competing workers can only admit it once. Complete the stored handler write and
its work token together. Cancellation or replacement deletes the arm together with its
work, so completion finds no token to settle. That fences pending work, including a
clear followed by recreation at the same time. Owner retirement fences both. Settlement that wins
first is final. Retain the completed arm while its instant stays selected so neither
restart nor an unrelated edit fires it again. Remove it when the projection goes
null. A fresh handler attempt sees now at least as late as the fired instant.
For Kotlin one-shots consume the same keyed Due row on successful settlement,
never a later replacement. Without an Elapsed rule, remove the row at its instant. A terminal refusal marks the arm failed without deleting
the original input. A required input of the Elapsed rule that is absent is such a refusal, and its
reason names the input. Fence stale work by retiring its token with no write and no
failure notice. Use a single settlement rule per deadline declaration,
with ordinary stored events for further consequences.

**Calendar policy.** Basic provides fixed intervals and five-field cron with an explicit
zone. Validate at publish, require positive intervals of at least one second and
strictly increasing next instants. Skip nonexistent local times, choose the earlier
instant for a repeated local time. Catch up once at the latest missed slot and preserve
the original cadence. Compute jumps without replaying missed writes. Serialize each
key's work. While busy retain one further catch-up at the latest slot. Treat a one-off
as an instant. No separate Once wrapper.

**Edits.** Reconcile published automatic schedules at startup and publish.
Unchanged schedules keep their next instant. Changed ones start strictly after publish.
Existing orders keep the instant in their record. On new or edited projections
use node 6's resumable scans over stored rows, including writes behind the cursor.
Keep tokens when the instant matches. Never reuse a token across owner lifetimes.
A scan and a simultaneous row write converge by validating the same row and
subscription revision before installing a token. Reconcile under publication and row validation
before admitting old index entries. Adding a deadline to old data can fire overdue
jobs. Show affected counts and this consequence before publish. Evaluate current
compatible Changes under the publication fence. Block deletion or incompatible
binding edits while subscribed jobs or captured work remain. Finish or explicitly
cancel them first. Stop future recurrence before draining its remaining work.

**Refusal and repair.** Refused work is kept as a `StoredRefusal`, written with its
completion: the work's key, which names the occurrence, handler and source, the
reason and the time. It ends with any owner the work read. The realm keeps the
newest 10,000 and logs the key of each. Keep payloads out of logs, and so the reason. Show failures on the entry in 7p. No automatic replay on rule or input
changes. A failed smithy order stays Forging. After correcting the requirement,
an operator uses an ordinary guarded Changes action to set a fresh end for that
still-forging order, without charging again. Resolve its diagnostic on replacement.
For other events use a compensating write and acknowledge the failure. Expose overdue age and
backlog. Transient storage conflicts retry the original work.

## Delivery and evidence

Built and merged: 7a to 7j, and from 7p the editor for schedules (#677). The rest of 7p is open.

Keep each row a usable PR around 2k product lines. Split a large row by the named
creator outcome, retaining its end-to-end guarantee. First prove each behaviour
red at the lowest sufficient layer, without mocks. Use the actual checker and
interpreter, realm setup with an injected clock and real storage, and normal-time
game requirements only for player-visible effects. Show each example on harness
Paper. A demonstration is not another copy of a lower-layer test.

| PR in dependency order | Usable result | Distinct proof |
| --- | --- | --- |
| 7a · Numeric and list providers, changes | Best score, leaderboard and reward selection by level | Real formula evaluation, empty and tied lists, budget refusal, checked arithmetic and competing score updates |
| 7b · Time and TimeRange | Countdown, temporary buff and stamina definition | Clock boundary, scalar round trip, range boundaries, conflict across expiry, decided replay, predicted correction |
| 7c · Calendar and display | Daily reward, weekend shop and formatted countdown | Calendar fixtures across short and long local days, invalid zone and format diagnostics |
| 7d · Requirements | Protected purse and a two-field credit policy | Realm races two spends, verifies one refusal and no partial reward. Nested limit edit, previous, clear, reset, accepted pure helper and rejected hidden read, skipped branch and publish while in flight. Game shows the refusal route |
| 7e · Stable choice | Random loot from Changes and Kotlin writes | Shared deterministic vectors through prediction, retry and restart, different run identities, repeated calls, constant previews and empty pools |
| 7f · Stored change events | Keep an offline achievement across a brief threshold crossing | Two commits before observation, owner reset, publication turnover, duplicate delivery, cycle rejection and absent/default distinction. Refuse a handler, reopen storage and verify its reason survives with no partial effect or automatic replay |
| 7g · Realm deadlines | Kotlin extension finishes a job while Paper is stopped | Reopen storage before and after admission and completion. Two contenders, replace at equal time, earlier insertion, cancellation, same-instant recreation, owner purge and progress under backlog |
| 7h · Deadline Event | Complete smithy with ordinary Changes and an owed result | Real published content through write, deadline and claim. Player can reconnect and collect once. Failure before commit leaves neither charge nor job. Repair a refused finish without a second charge |
| 7i · Recurrence | Shared weekly offer rotates without logged-in players | Stable phase over restart, missed weeks, daylight changes, edit/delete, overlapping work, no unbounded replay |
| 7j · Live choices | One visual gate over the same library | Distinct and repeated weighted links, stable occurrence and chain rolls, refusal and merge behaviour |
| 7p · Panel with node 2 | Discover, edit, complete and diagnose the above in existing editors | Testkit edits a requirement and a schedule, previews a zone and next times, shows incompatible inputs and preserves refused links after edits |

The table gives the default order. The library, whole-row checks and time can
start from 6 and G. Calendar and the deadline source require 7b. The deadline
entry requires the source and 7f's durable content bindings. Recurrence requires
the clock, calendar and source. Live choices require 7e. Let node 8 consume clock
reads after 7b and node 18a consume SDK deadlines after 7g. Keep 7p independent of
runtime release and integrate each corresponding field as node 2 permits.

If 7f exceeds the slice budget, first land refusal evidence and repair for existing
Kotlin stored handlers, then the end-to-end Variable Event change including its
live handoff. Split 7j at chain identity, retaining gate callers until the single
replacement lands. Do not ship duplicate entries or leave two writers active.

Each runtime PR includes its catalog and authoring checks, examples, inline help and
generated consumer updates via xtask generate. Keep generated output out of git.
7p supplies the editor integration once 2 is available. Preserve existing compatibility
policy for this pre-release by replacing consumers together without shims or migrations.
Run xtask check --list against the PR base, every selected area and quality, including
realm-scale for deadline cost. Review each PR once for code health, verify original
blockers only on recheck. Look for leftovers, callers, siblings and forwarding paths.
No manual servers, deployment or build changes. No release workflow or bot changes
expected. Recheck CI selection if a shared catalog or generator changes.

### Integration seams

- In 7a and 7d use SDK providers and the Changes checker for ordinary operations.
  Extend Variable and published field metadata for requirements. Propagate guard
  discovery to both submission codecs and check actual variable writes in the shared
  ledger before adding them to the proposed view. Validate defaults with the same
  evaluator. Preview refusals without effects. A negative requirement example must
  be rejected even when the forbidden read is inside a helper.
- In 7b move the clock sample inside the retry callback. In 7e the write
  gets its own id when it is captured, stored and sent with it, because engine, epoch
  and sequence are not known until dispatch. Check that the
  transaction sees one time and one run across all its fields. In 7j add the event ID at
  the sink boundary and preserve it in chain context. Never spend randomness while
  discovering field dependencies.
- For 7h and 7i reuse the deadline that 7g put beside the changed rows of stored work.
  Work is an occurrence when it has either.
  Dispatch via the existing rule registry, extend codegen for elapsed handlers,
  and preserve before/after, work tokens and recipient lifetime checks. Keep one
  completion path. Content subscribers resolve their key roles and portable
  fields under the same publication as their write. The initial binding domain is
  Unit or one protagonist, with SDK keys for multi-role records. No synthetic guild
  IDs. Bind recurring global events without enumerating held protagonists.
- Check scale against node 6 on identical data. Record idle wakeups, backlog drain,
  delayed foreground submissions and hot-key retry cost. Demonstrate bounded page
  reads as future timers grow, and ordinary writes making progress under catch-up.
  Include crash after a lost reply and a schedule edited during startup reconciliation.

## Handoffs and exclusions

- Node 8 consumes clock reads for watched formulas and audiences. No polling all
  players here. Node 9a carries occurrence identity, which rolls use. Node 10C needs the existing
  tracked reads. Node 11 supplies variables with other keys and with fields, so a guild is a variable. There are no groups. Use global and player keys
  in current demos. [Use Book](book-composition.md) (31a) rebinds subscriptions per use of a book and isolates timers.
- Node 16 consumes the engine clock for elapsed step time. Node 18a consumes keyed
  deadlines for waits and guards the timeout against readiness. Frame timing stays
  on the playhead. Node 25 can reuse expiring highlight deadlines. Nodes 28 and 29 own
  future schema and legacy import questions. Keep nested editor path identity on
  the panel communication workstream until its consumers need it.
- Preserve the original restart, renewal and two-engine guarantees in realm tests.
  No reaction framework, offline chain interpreter, arbitrary delayed callbacks,
  retroactive scans for requirements, specialised cooldown editor, economics system
  or calendar-driven fan-out over every stored key.

## Not proven

- **Deadline cost at scale (7g, 7h).** `realm-scale` measures editing and searching large books. It has no
  stored values and no deadlines, so idle wakeups, backlog drain and delayed submissions are not measured.
- **A cycle through an engine (7h).** The links of a Deadline Event can start an entry whose changes arm the same
  deadline again. That write arrives as a new submission, which does not carry the deadlines behind it, so the
  realm accepts it. With `now` it goes round about once a second while a player is there to start the links.
