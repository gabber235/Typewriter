# Live data

How Typewriter tracks state that lives on an engine (health, position, region, audience membership), routes it between engines, and keeps working when a protagonist moves between servers. Stored, saved data is in [stored-data.md](stored-data.md). Events, handlers, and parameter resolution are in [events-and-handlers.md](events-and-handlers.md). The primitives on one page are in [overview.md](overview.md).

## Live data never notifies

Engine state (a player's health, the block under their feet) has no change signal of its own. Typewriter never asks the engine to notify it. Instead, ordinary handlers turn live state into tracked values, and everything downstream (formulas, derives, reactions) recomputes from those tracked values automatically.

A change that has no event behind it is found by looking: a handler on an ordinary event such as `Tick` reads the state and returns the new value.

## Live mirrors

A `Live` value is a mirror of live engine state. It is immutable, keyed by identities through `@Key` fields, never saved, and maintained only while something demands it.

```kotlin
data class Health(@Key val protagonist: Protagonist, val value: Double) : Live
```

`Live` sits next to the other keyed value kinds:

| Kind | Saved | Lifetime | Mutable |
| --- | --- | --- | --- |
| `Stored` | yes | until a key identity ends | through `Changes` |
| `Hold` | no | while a derive returns it, plus grace | no |
| `Live` | no | while demanded | no (a new value replaces it) |
| `Runtime` | no | with whatever created it | yes |

`Runtime` objects (mutable, local, such as an NPC activity) are covered in [interactions.md](interactions.md). Holds are covered there too.

### Generic mirrors

When the value type alone says what a mirror means, the mirror needs no record of its own (decided 2026-11-05). Core has one generic `Live` type, and an alias gives it a short name without adding a type. So `Position` is one type, whether stored in content or read live.

```kotlin
data class Mirror<K, V>(@Key val key: K, val value: V) : Live

typealias PlayerPosition = Mirror<Protagonist, Position>
typealias NpcPosition = Mirror<Npc, Position>
```

A bare value keeps its own record, because `Health` and `Hunger` would both be `Mirror<Protagonist, Double>`. So does a value used twice (main and off hand are both `Item`) and a mirror with several keys (`InRegion`).

### Writers

A mirror is written by handlers that return it. The handler's return type tells KSP which mirror it produces.

A writer copies a small engine property, so it runs on the owner thread at tick end, in step 2 of the [tick pipeline](events-and-handlers.md#tick-pipeline), and only for demanded keys (decided 2026-11-04). This copy is the mirror; there is no separate live copy. A writer runs once per tick and key, however many of its events fired, so at most one `Changed` per tick follows from how it runs. KSP rejects `suspend`, stored writes, and effects in a writer. Anything computed belongs in a derive over the copy, which leaves the owner thread. KSP cannot see a slow body, so this rests on writers being tiny. An engine with no tick, such as the panel engine, runs a writer at once on a worker.

```kotlin
// A tiny value: one writer, polled every tick while demanded.
@Rule
fun Tick<EveryTick>.health(player: PaperPlayer): Health = Health(player.protagonist, player.health)

// A big value: a slower poll, plus the events that change it.
@Rule fun Tick<EverySecond>.inventory(player: PaperPlayer) = player.inventoryMirror()
@Rule fun InventoryClick.inventory(player: PaperPlayer) = player.inventoryMirror()
@Rule fun PlayerDropItem.inventory(player: PaperPlayer) = player.inventoryMirror()
```

Phase decides which value a reader sees. A writer in the Unit phase (after the event was allowed) records the post event value; verdict handlers on the same event still see the pre event value.

Returning `null` means there is no value for that identity; a handler that asks for it is skipped.

### First read

A tick writer also gives the first value (decided 2026-11-04): when a key becomes demanded, core runs the writer once, whatever its poll rate. So no separate first read handler exists. A tick writer is the default, since a poll cannot miss a change that fires no event, such as another plugin's `setHealth`. Event writers are for a big value, as above, or a value only an event carries; a mirror with only event writers has no value until its event fires. The first value starts tracking, so its `Added<T>` carries `because = Tracking`.

### Added, Changed, Removed and Because

Mirrors, holds, stored values, and watched formulas all emit the same lifecycle events: `Added<T>`, `Changed<T>(old, new)`, `Removed<T>` (decided 2026-11-04). `Added` and `Removed` carry `because: Because`, and `Changed` is always a real change:

| `Because` | Meaning | Examples |
| --- | --- | --- |
| `Value` | the value really appeared or vanished | the player entered or left a region; a derive started or stopped returning a hold; a stored value was written or cleared |
| `Tracking` | tracking started or stopped | join, quit, server move, connection closed, first or last reader |

A handler sees both, and `because` lets it filter. Owed state reacts to both on purpose, so it also acts at join. Stored only handlers run on the realm and only ever see `Value`.

```kotlin
@Rule
fun Removed<InRegion>.leftArena(chat: HasChat) {
    if (because == Because.Value) chat.send("You left the arena")
}
```

### Equality, rate, and threads

- Equality is defined by the mirror type, so a record chooses its own precision. A `Mirror<K, V>` uses the equality of `V`, so every small move of a `PlayerPosition` is a change. That cost is not measured.
- At most one `Changed` fires per mirror and identity per tick; the last value in the tick wins.
- Writers run on the thread that owns the identity. Other threads read the last committed value without a thread hop.
- A miss on the owner thread runs the writer inline. A handler on a worker that misses waits for the next tick end, which is the one owner visit in the chain limit; it is never silently skipped (decided 2026-11-04). A key whose subject is held on another engine follows [Demand across engines](#demand-across-engines).

### Reading a mirror in a formula

Every `Live` type generates a reader, by the same rule as a `stored()` reader (decided 2026-11-04). KSP generates a `live(...)` call from the type, and the keys become parameters filled from scope:

```kotlin
data class Health(@Key val protagonist: Protagonist, val value: Double) : Live
live("health", keys = { protagonist: Protagonist }, value = Double)
// health(protagonist): Double

data class InRegion(@Key val protagonist: Protagonist, @Key val region: RegionEntry) : Live
live("inRegion", keys = { protagonist: Protagonist, region: RegionEntry }, value = Boolean)
// inRegion(protagonist, region): Boolean
```

```
health                        // protagonist from scope
it.protagonist.health         // a dot call fills the first key
inRegion(arena)              // a key scope cannot fill is an argument
health.all                    // every key, on every engine
health.orNull                 // null when there is no value
```

- **Shape:** one `value` field gives that value, several fields give a record (`location.x`), keys only gives `Boolean` (does the value exist).
- **Name:** a `Mirror<K, V>` reader is named after `V`, so `Mirror<Protagonist, Position>` gives `protagonist.position` and `Mirror<Npc, Position>` gives `npc.position`.
- **Read only:** there is no `Settable`, since a mirror has one writer.
- **Engine only:** a reader also takes `engine` from scope, so a formula on the realm, such as a `ReactionScope` field, gets a normal resolution error.
- **No value** (decided 2026-11-04) is one rule, however it arose: the subject is offline, or a writer returned `null`. As with a handler's `Health` and `Health?`, the creator states which they mean:

  ```
  health < 5                 // sure it exists; otherwise Failed(at, NoValue)
  health.orNull ?: 20        // unsure; Double?
  nearestNpc.orNull?.name
  ```

  A first read before the first value is never visible: an inline read waits for the next tick end. A bare inline read that finds no value is a real mistake, so it fails by the [field table](formula-language.md#exceptions) and the panel shows it. A bare read in a watched formula has no value and nothing is reported: a quit is `Removed(Tracking)`. With `.orNull` a watched formula keeps a value, so a quit is `Changed` to `null`.
- **The body is one tracked read of that key**, so it has no input to hide. `FormulaReads` holds the filled keys as context reads and the reader as the provider.
- **Live data reaches a formula only through a mirror.** A handwritten provider function is pure, so a value that changes on its own, such as a server's mood, is a mirror with a reader.

## Demand

Mirrors and lazy sources share one notion of demand. Demand is per identity and key, and it exists only where some reader could actually run, meaning all its other parameters are satisfiable.

Demand is necessity in the `TrackedGraph` (decided 2026-11-04), not a separate registry. Every reader is an observer of the graph, and a key is demanded when a path leads from an observer to it. A derive input therefore needs no registration: the derive's own read is the path. A key that becomes necessary runs its writer and starts its producers; a key that stops being necessary waits out its grace, then fires `Removed<T>` with `because = Tracking` and stops its producers. The graph reports each input that opened or closed to a demand listener, and an engine's graph forgets a result once its demand ended and its grace passed (decided 2026-12-04, [query-graph.md](query-graph.md#demand)); the realm's graph forgets nothing. The plan proves that the graph fits handlers on workers and several owner threads, and measures its cost per tick; if it fails, a registry can sit behind the same observer calls without changing readers.

Readers that create demand:

- formula subscriptions (for example a watched dialogue text)
- derive inputs
- parameters of suspended handlers
- queued step give up formulas
- book conditions: every published book's condition, for every held protagonist (`HeldBookConditions`); a plain value condition reads no formula, so it holds no formula input open ([book-composition.md](book-composition.md#6-conditions))
- handlers on `Added<T>`, `Changed<T>`, `Removed<T>`, gated by their other parameters and by `Candidate` keys
- session presence: the sessions of each protagonist a session event handler could run for ([Session presence](#session-presence))

A one shot handler parameter pulls once (running the writer if missing) and does not subscribe. Producing handlers run only for identities with demand; KSP knows which mirror each handler produces from its return type.

### Keyed derives

A computed mirror is a derive over a copy, with one graph node per demanded key (decided 2026-11-04). A derive parameter named like a `@Key` of the result is filled from the demanded key, so a producer never lists its keys:

```kotlin
data class InRegion(
    @Key val protagonist: Protagonist,
    @Key val region: RegionEntry,
) : Live

@Rule
fun Tick<EveryTick>.position(player: PaperPlayer) =
    Mirror(player.protagonist, player.location.fromPlatform<Position>())

@Rule
fun PlayerPosition.inRegion(region: RegionEntry): InRegion? =
    InRegion(key, region).takeIf { region.contains(value) }
```

The check runs on the worker and reruns only when the position changes. Entering and leaving a region is `Added<InRegion>` and `Removed<InRegion>`; there are no separate enter and exit events.

### Demand for subscribed sources

Every source, plain or subscribed (`Tick<S>` and other real events with a subscription, see [events-and-handlers.md](events-and-handlers.md#writing-a-source)), uses the same demand, per key (decided 2026-12-04). A key is the event's subject and subscription (`EventKey`), so only the keys that currently have a runnable handler are active. The engine opens a source before its first wanted key, tells it each net change in graph order, and closes it after the last key's grace:

```kotlin
interface Source<E : Event, S : Any> : EnginePart {
    fun open(sink: Sink<E>): Serving<S>
}

interface Serving<S : Any> : AutoCloseable {
    fun changed(opened: Set<EventKey<S>>, closed: Set<EventKey<S>>)
}
```

The same key is the row of the cross engine demand bucket ([Demand across engines](#demand-across-engines)).

## Finders are mirrors

Anything that "finds" a value for a handler (the nearest NPC, NPCs in range) is a `Live` type plus producing handlers. Extensions add value types, never resolution logic.

- A `Tick` handler gives the first value and keeps it current while it is demanded.
- `null` means no value, so the handler is skipped.
- Free keys iterate: a handler runs once per value.
- `Removed<T>` cancels a suspended handler that resolved it.
- A parameter nothing can produce is a build error.

```kotlin
data class NearestNpc(@Key val protagonist: Protagonist, val npc: Npc) : Live

@Rule
fun PlayerPosition.nearestNpc(npcs: All<NpcPosition>): NearestNpc? =
    npcs.minByOrNull { it.value.distanceTo(value) }?.let { NearestNpc(key, it.key) }
```

### Parameterized mirrors

A parameter is a key, and a key is an identity. Content configuration is an entry, so the entry reference is a key:

```kotlin
data class NearbyNpcs(
    @Key val protagonist: Protagonist,
    @Key val trigger: NearbyTriggerEntry,
    val npcs: List<Npc>,
) : Live
```

A parameter that exists only in code uses one wider mirror, and the handler filters it.

## Derives with a Live result

A maintained `@Rule` uses its result type to select a policy. `Stored` is saved, `Hold` is live with priority and grace, and `Live` is a computed mirror (demand driven, never saved). The `Stored` and `Hold` forms are in [stored-data.md](stored-data.md) and [interactions.md](interactions.md).

Derive inputs are tracked; incrementality comes from read tracking and early cutoff (an unchanged result stops propagation).

### Stored derives over mirrors

A stored derive that reads a mirror keeps its last result when the input vanished with `because = Tracking`. Group sync from a placeholder or world therefore keeps the protagonist's last group while they are offline. A stored derive that reads mirrors cannot run offline; the realm flags it (see checks).

## Formula changes

Formulas read mirrors like any other input. On the engine, evaluation records its reads in the same `TrackedGraph` the realm uses ([formula-language.md](formula-language.md#interpreter)); each read kind has a change signal that sets the matching input, and observers update the watched formula's mirror:

| Read | Change signal |
| --- | --- |
| stored value | `Changed<T>` |
| mirror | `Changed<T>` of the `Live` type |
| content | hot publish |
| `now` | timer recheck |

A formula is evaluated in one of two ways (decided 2026-11-04):

- **Inline.** A chain field, a `Changes` prediction, or a verdict field walks the formula once on the thread that asked, over committed values, and keeps nothing. It never changes the graph, so it needs no lock; where a published result exists for a part's key, it reads that instead of walking. A demand it creates is posted to the next recheck.
- **On change.** Watched formulas and `Live` and `Hold` derives live in the graph. Step 2 of the [tick pipeline](events-and-handlers.md#tick-pipeline) hands the changed values over, and the worker marks what depends on them, recomputes only that, and stops where a result is unchanged. Results become visible together as one revision, then lifecycle events queue chains. Only this recheck touches the graph. If it is still running when the next tick ends, those changes merge into the following one, so a slow formula delays derived values and never the game. An engine without a game tick rechecks when inputs change; the plan decides how often.

A watched formula is a mirror (decided 2026-11-04), so it needs no event of its own. Demand, equality, seeding, and `Because` all come from mirrors:

```kotlin
data class Watched<T>(
    @Key val at: BoundPath<Var<T, *>>,
    @Key val subject: Identity,
    val value: T,
) : Live

@Rule // a real change, so old is never null
fun Changed<Watched<Boolean>>.start(trigger: Candidate<FormulaEventEntry>) { ... }
```

- A condition becoming true is the Boolean case. A trigger can fire whenever a formula's output changes and receives the old and new value. A reaction when a variable crosses a line is an event entry on `Changed<Variable>` or `Changed<Watched<T>>`, not a variable reaction.
- `Added` fires once every input has a value. `Removed` fires when a watch ends or an input loses tracking, with `because = Tracking`, so a quit never looks like a real change:

  ```kotlin
  // protagonist.inRegion(arena), then the player quits
  Removed<InRegion>(because = Tracking)
  Removed<Watched<Boolean>>(because = Tracking) // not Changed, so a trigger stays quiet
  ```

- A trigger handles `Changed` only, so a formula that is already true at join does not fire; handling `Added` too is an "also at join" option. A crossing while offline is missed; when it must arrive, use owed state ([stored-data.md](stored-data.md#offline-changes)).
- Like every mirror, at most one `Changed` fires per tick, so a flip and back inside one tick fires nothing. Legacy `FactChangeEventEntry` watched every change.
- For the plan: how a handler narrows to one entry's field through `Candidate`. Only formulas that read `now` recheck on a timer. `Watched` stays one mirror per subject, and computing is shared underneath by what a formula reads ([formula-language.md](formula-language.md#what-a-formula-reads)).

PlaceholderAPI is a provider function (`context(engine: Engine) fun papi(name: String)`) backed by a `Tick` mirror that is polled only where a formula uses it.

## Audiences

Audience entries stay their own entry system: trees, enter and leave, children. There is one formula audience (decided 2026-11-04), and one running audience that is in while one of its steps runs ([interactions.md](interactions.md#lifetime-running-audiences)). Its criterion runs per protagonist on that protagonist's engine, and membership is a mirror. Objectives likewise stay their own entry system (display, tracking, progress); only their criteria become formulas.

```kotlin
data class AudienceMember(val protagonist: Protagonist, val since: Instant, val here: Boolean)

interface AudienceContext {
    val protagonist: Protagonist
    val engine: Engine
    val considered: List<AudienceMember>
}

data class FormulaAudienceEntry(
    override val children: List<Ref<AudienceEntry>> = emptyList(),
    val criterion: Var<Boolean, AudienceContext>,
) : AudienceEntry

data class InAudience(
    @Key val protagonist: Protagonist,
    @Key val node: AudienceEntry,
    val since: Instant, // when they entered; core stamps it and equality ignores it
) : Live

data class Members(@Key val node: AudienceEntry, val value: List<AudienceMember>) : Live

interface AudienceEntry : Entry {
    val children: List<Ref<AudienceEntry>>
    @As(Parent::class) val parents: List<AudienceEntry> // computed from children in published content
}

@Rule
fun AudienceEntry.inside(
    protagonist: Protagonist,
    @From(Parent::class) inParents: List<InAudience>,
    criterion: Boolean,
): InAudience? = ...
```

```
health > 5                                                                      // this player
considered.sortedBy { it.since }.take(5).any { it.protagonist == protagonist }  // first 5, whole network
considered.filter { it.here }.size < 20                                         // this server only
spawn.members                                                                   // everyone in spawn, also on other engines
spawn.contains(it.protagonist)                                                  // one key read
```

- A criterion is one kind of formula, so it can read anything a formula can: stored values, mirrors, also a mirror on another engine. A read that crosses engines costs publishes; the `info` finding for `All<T>` of a frequently changing mirror flags it.
- `considered` is who can take a place: every game session on the network at a root, otherwise the members of its parents. Panel users take no place. `here` means this engine holds their session.
- `considered` exists only in a criterion. `spawn.members` is a reader usable in any formula. A criterion reading its own node's members, even through other nodes, is an error at publish.
- `spawn.contains(protagonist)` is a plain definition over the `inAudience` key read: it reads one key, so it does not publish everyone. It replaces `InAudienceFact`.
- Engines can disagree for a moment on a shared cap such as "first 5"; they converge as `sessions` and `InAudience` arrive.
- A node is a root when it has no parents. Otherwise it needs at least one parent holding the protagonist, as in legacy (decided 2026-11-04).
- Legacy `inverted` becomes `not` in the criterion: a child under an unmet parent stays out either way. The 18 legacy filter entries (Criteria, Cron, Region, HoldingItem, ...) become formulas through the importer.
- A child recomputes when a parent's membership or the published links change. A branch nobody reads is not computed.
- A parent removed with `because = Value` removes the child with `because = Value`, and a quit removes both with `because = Tracking`.
- There is no offline last known audience.

Enter and exit triggers stay separate entries: `TriggerAudienceEntry(onEnter, onExit, fireOnJoin = true)`. Like legacy, enter fires on every join by default. Exit fires only on `because == Value`, so quitting or moving servers does not count as leaving.

Displays derive from membership: a `SidebarHold` is derived from `InAudience` with its text as a tracked parameter, and a handler on `Changed<SidebarHold>` updates the game. Competing displays of the same hold type are settled by hold priority ([interactions.md](interactions.md#holds)).

### Demand across engines

Node 8 extends local demand to other engines. A remote handler creates demand for its source keys even if the producing engine has no local handler. Combine local and remote keys before notifying `Serving`. Removing one consumer must leave the source open for the others. Once the last demand expires, release it. Prove delivery through 9a separately from observing the source open and close.

Demand crosses engines through two KV buckets (decided 2026-11-04), replacing `Indexed`. A reader anywhere creates the demand that publishes a mirror, for one key or for every key of a type.

```
demand_<realm id>     <type>.<keys>.<reader engine>    one entry per reader; `_` stands for a free key
mirrors_<realm id>    <type>.<keys>                    MirrorEntry { holder: EngineId; value }
```

- **Same pattern as sessions.** Both are [leases](#leases), rewritten every 20 seconds with a 60 second TTL and checked by revision, so a dead reader stops demand and a dead producer ends its values. A server move rewrites the same key, so a reader sees no removal while the key is vacant; the newer claim holds the key, and the old holder's late write fails and it stops.
- **Reader.** A watch on the key pattern delivers current values, then updates, and sets them as `TrackedGraph` inputs. A put sets the value, a delete is `Removed` with `because = Value`, and an expiry (`MaxAge` marker, a purge in the watch) is `Removed` with `because = Tracking`.
- **Producer.** Every engine watches `demand`. A demanded key this engine can produce becomes necessary here, exactly as if a local reader had asked.
- **Rate.** A key is published at most 4 times a second across engines, keeping the latest value; local readers stay on every tick.
- **The browser never touches the buckets.** A tab watches through the panel engine, and the panel engine is the reader ([panel-engine-communication.md](panel-engine-communication.md), question 15).
- **Which reads cross** (decided 2026-11-04). `All<T>` of a mirror always means every engine; there is no local variant until a reader needs one. A key read crosses when its subject is not held here. A query without a subject does not cross, because it runs on each owning engine. Live identities and traits never cross, because they have no wire form, and stored values come from the realm. A mirror with a live identity as a key or value has no wire form either, so it stays on its engine: `All<NpcPosition>` is this engine's NPCs, and `NearestNpc` of a protagonist on another engine has no value.
- **One shot read of a key on another engine** (decided 2026-11-04). An after handler writes the demand and waits up to 1 second for the value, only on a miss (the plan measures this limit). A subject with no session skips at once; a value that does not arrive skips the handler and is logged. A verdict never waits, so KSP rejects a verdict with a non nullable mirror or stored parameter keyed by a field other than the subject; with `Health?` a miss is `null` and the verdict says what it means. A verdict that needs a value every time reads `All<T>`. The demand entry lives out its TTL unrefreshed, so a read soon after is a hit.
- **Remote values feed the graph.** Reads and derives rerun; lifecycle handlers run only on the engine that owns the mirror, so nothing runs twice.

JetStream is right here though it was rejected for `Changed<T>` (see Lost pushes), because the realm holds the truth for stored values and a read exists. A mirror has no such store: the bucket is that read.

## Session

`Session(protagonist, id: SessionId) : Identity` is one connection of a protagonist. The engine kind supplies the sessions it has right now as one observable set, each with the instant it connected (decided 2026-11-25):

```kotlin
interface OnlineSessions {
    fun observe(changed: (Map<Session, Instant>) -> Unit): AutoCloseable
}
```

- The set is the one source of an engine's sessions: a session added is claimed at once, a session removed is left vacant at once, and each refresh writes exactly the sessions in the set, so a missed quit cannot keep a session alive.
- A session is claimed at its join (decided 2026-12-05). The keeper applies each change of the set on the thread that made it, before that thread goes on (`SessionSet`), and the claim reaches the engine's graph on that same thread, so a platform event of the join already finds the session held and a source of it has its key. A claim only records the session; its write goes out later on the leases' own scope, off the tick.
- Paper keeps it from its online players, starting from `onlinePlayers` and changed by join and quit on the main thread: the session listener reports the join at `LOWEST`, before any source of the join decides, and the quit at `MONITOR`, after every other listener of it, so a quit handler still finds the player held. The panel engine keeps it from its open tabs, and the conformance engine uses the same set.
- The engine kind stamps each connection where it happens: Paper with the player's own login instant (`Player.getLastLogin()`, which Paper sets at each login before the join event), at the join and for players already online when the listener starts, so a reloaded engine never claims as newer than a connection made elsewhere since; the panel engine at a tab's first heartbeat. The session's claim carries that instant, so an engine that sees a join late never displaces a newer connection.
- A session added and removed again before its claim wrote anything is never written.

| Engine kind | Session id | Survives |
| --- | --- | --- |
| Minecraft | the player's UUID (one login per UUID behind a proxy; Paper receives no connection id) | server moves, rejoins while the session is vacant |
| Panel | per tab id kept in sessionStorage on web, and for the app run on desktop and mobile | reloads; each tab is its own session, held by the panel engine (vacancy 45 s after the tab leaves) |
| Future engines | defined by the engine | engine specific |

- A protagonist may have several sessions at once (tabs, Minecraft plus panel).
- A session ends when it stays vacant longer than the vacancy set per engine kind (about 10 seconds for Minecraft). A vacant session is alive but held by nobody: its engine released it when the protagonist left, so a server move or a rejoin takes it over and nothing it owns ends, but nothing is sent to the engine the protagonist left, and `HoldersOf` does not list it (decided 2026-11-25). The vacant entry still names the engine that left it (decided 2026-12-04). Ids come back: a player who ended a session while the realm was down and then returns simply keeps the session and its values. This is accepted (2026-11-03).
- A protagonist is online while it has at least one session. Three core events follow from this:

| Event | Fired by | When |
| --- | --- | --- |
| `SessionArrived(session)` | the engine that now holds the session | at the claim, not when its write lands (decided 2026-12-04), every time an engine takes a session: join, relog, server move, return after a crash, a claim again with a new connection, and a write back after the key expired under the claim |
| `ProtagonistJoined(protagonist)` | that same engine | the claim's first write found no entry, and the protagonist's followed sessions hold none that began before this one; always after `SessionArrived` |
| `ProtagonistLeft(protagonist)` | the engine named in the last key | the protagonist is offline, this engine no longer claims it, and the last entry it saw named it, as holder or as the engine that left a vacant key |

- `ProtagonistLeft` means gone everywhere and is best effort: after a crash or a server stop no holder is left, so it does not fire. It runs once the last session's vacancy ended, so the player is no longer available; work that needs the player belongs to the session. Cleanup that must always happen uses session scoped values, which the realm removes.
- Of two first sessions that begin at the same moment on two engines, the one that began earlier joins (the smaller session id on a tie): each engine decides once its follow of the protagonist caught up, so both join only when neither could read the other's entry yet. This is rare and accepted.
- During a NATS outage `SessionArrived` may precede `ProtagonistJoined` by the length of the outage, since handlers keep working without NATS ([events-and-handlers.md](events-and-handlers.md#emitting)).
- A key that expired while the protagonist stayed connected makes no leave and no join: the session begins again when its engine writes it back, so `SessionArrived` fires again, once for each new life of the key under its claim.
- Sessions claimed before the event runtime started arrive with it: a reload fires `SessionArrived`, never `ProtagonistJoined`, since its write finds its own entry.
- A session event runs where its lease fact was seen, without the hold gate, since a leave runs on the engine that held the protagonist last and no longer holds it. What its chain starts for the same protagonist, such as a leave entry's linked steps, runs there too.
- Values keyed by a session are removed when it ends.

### Session presence

What an engine follows of the `sessions` bucket is not a fixed scope (its own players, or the whole bucket) but follows demand in its tracked graph (decided 2026-12-04), so it goes in and out with who is online and which content is enabled. Seen from one engine the bucket is a graph input with the two [lease](#leases) halves: the holder half is its own claims, the reader half the sessions of each protagonist the graph demands, one key filter per protagonist, closed after the demand grace.

- `HoldersOf(subject)` and `Online(subject)` are graph queries over both halves, and `HoldersOf` is the one way to ask who holds a subject (decided 2026-12-06). This engine's claims answer without the broker; every other holder comes from the followed sessions, and a vacant session is online but has no holder. A protagonist's followed sessions have no answer until its follow caught up, so a query reading them fails as not loaded yet and reruns when they arrive; a closed follow loses its sessions.
- The emit gate and the sources read only the holder half, so a chain never waits on NATS.
- The session events follow a protagonist only while a handler could run for it: each claimed protagonist while a handler of `ProtagonistLeft` could run for it with the content applied now, each that left until its leave is decided, and each whose join waits for its sessions while a handler of `ProtagonistJoined` could. An event entry is such a handler only while one is published about the event and applies to the protagonist.
- Sessions hold no write lease: every stored write is a realm transaction ([stored-data.md](stored-data.md#where-values-live-at-runtime)). Mirrors live on the engine that produces them.

`Engine(id: EngineId) : Identity` is one engine, a core identity like `Session`. `EngineId` is the stable topology `engine_instance` record id, so the identity survives restarts and ends only when the engine leaves the topology. The panel engine has no record: one runs per realm, so its id is `panel.<realm id>` and it ends with the realm. A local engine run with no topology is named after its realm alone, `local.<realm id>`. The engine kind is the engine artifact id from the topology, open to third party engines ([panel-engine-communication.md](panel-engine-communication.md) question 10).

### Wiping a protagonist

Game verification runs every requirement on a warm player and wipes that player first (decided 2026-11-07, [game-verification/README.md](game-verification/README.md#obligations-on-typewriter)). The framework wipes Minecraft's and Paper's own player state, then fires its `PlayerWipeEvent` on the main thread and starts the requirement once every listener returned. Each plugin resets what it keeps for the player on that event; the framework never reaches into a plugin.

Typewriter's Paper engine owes two things on that event:

- It clears its live state for the protagonist as if the player had never joined: mirrors keyed by the protagonist, holds and their snapshots, running steps, queued chain starts, and session values.
- It asks the realm to [purge the subject](stored-data.md#purging-a-subject), so stored values go too.

The framework starts the next requirement once every listener returned, and Paper fires the event on its main thread, so the listener cannot wait there for the realm. How the next requirement starts only after the purge committed is open for the event core; whatever it picks must not block Paper's main thread on the realm. The event exists only on the test Paper, so the engine's listener lives in a part that loads there and nowhere else (how that part ships is for the plan).

## Engines and traits

An engine runs published content through extensions ([../vision/engines.md](../vision/engines.md)). None of the primitives is Minecraft shaped, so the same model serves Paper, the panel engine, and future engines.

- `Tick` is a capability, not core.
- Tracked inputs for formulas and derives are an extensible set of sources (the panel engine tracks draft content).
- A hold handler that asks for a trait runs per live connection of the holder (a Minecraft session, a browser tab), not per server ([interactions.md](interactions.md#lifecycle)).
- Engines share stored state only through the realm; cross-engine events travel directly between engine inboxes in 9a (see Routing); interactions do not span engines.

### Live capability traits

An engine provides live traits for its identities, such as `PaperProtagonist : Player, HasChat, ...`. A trait gives live access and effects (teleport, packets, inventory). Traits are small, one per capability (`HasChat`, `HasPotionEffects`), so handlers combine them; there is no large trait such as `Living`. Optional capabilities are plain Kotlin type checks.

A handler asks for one parameter per trait, ECS style. Parameters of the same identity kind refer to the same identity; typed roles (`@As`, `@From`) split them when an event has two.

```kotlin
@Rule
fun SwapHands.heal(health: HasHealth, inventory: HasInventory) = ...
```

When the subject is a group, protagonist kind parameters iterate its members; see [events-and-handlers.md](events-and-handlers.md#resolution).

Capabilities declare their formula functions as interfaces that engines implement; see [formula-language.md](formula-language.md#members-and-providers).

Where a handler runs, threads, wire verdicts, live anchors, and cancelling follow the parameter types; see [events-and-handlers.md](events-and-handlers.md#where-a-handler-runs).

## Routing

Routing is hybrid: an event goes where a handler for it can run, and engines run what they can locally.

What the realm owns goes through the realm:

- stored commits
- `Changed<T>` pushes (the realm knows which stored keys each engine demands and pushes to that engine's own subject; see Lost pushes below)
- `Due` firing; its handlers run on the realm, and live work follows the commit ([stored-data.md](stored-data.md#due))

Engines write the `sessions`, `demand`, and `mirrors` KV buckets themselves (see NATS JetStream).

**Delivery status.** Local dispatch and the sessions watch are on `features/v1`. The following cross-engine exchange is the design in #582 (9a). Node 8 must also open a source for remote demand. Forwarding cannot recover an occurrence that was never observed.

Events and live effects for an identity go to the inbox of every engine that holds it (decided 2026-11-22, node 9a). Use the merged `HoldersOf(subject)` query over local claims and demanded session follows. A cold follow must catch up before concluding that there are no holders. Resolve per identity kind: a protagonist's holders are the engines holding one of its sessions, a session's holder is the engine holding that session, and an engine holds only itself. Every new identity kind adds one case there and no subject family; a server move changes the holder in the copy, and a sender that hears `not_held` waits for its copy to change and resolves again.

- **The sender asks, the holder only answers** (decided 2026-11-22). An ask carries the occurrence and a wait. The holder queues the occurrence at once and answers within the wait, either with the final `EventResult` or with `running`; the sender asks again with the same `OccurrenceId` until the answer is final. One exchange covers the usual case, and a crashed holder shows within seconds instead of at a resend deadline.
- **One rule for every delivery** (decided 2026-11-23). The sender retries until an answer or timeout. A running holder shares one execution for retries while its occurrence table retains the id (`DeliveryTimings.kept` after the last ask for a completed run). Waiting for the merged result is the sender's only choice; forwarded source events and handler emits do not wait. The origin only names the cause.
- **Timings** (`DeliveryTimings`, one value an engine kind may bind): the wait is 200 ms normally, 0 when nobody waits for the result or more is queued for that holder, and 3 s when asking again after `running`. A lost exchange is asked again after a gap that doubles from 50 ms to 1 s, and each ask allows 1 s for the answer beyond its wait. No answer within 5 s gives `no_response` for that holder, and a whole delivery ends with `timeout` after 60 s.
- **Holder failures are results.** `not_held` resolves again; `forgotten`, the answer to an ask that says it had an answer before about an occurrence the holder no longer knows, means the holder restarted and gives `holder_restarted`. A holder that cannot decode the event or finds it about another identity than its subject answers `Failed` (`unknown_type`, `subject_mismatch`).
- **Open for 9a, restart before the first reply.** If the holder applies an effect, its first answer is lost and the process restarts, the retry has no prior answer to report. The replacement process can execute the same id again. Test this case before promising deduplication across restarts. A reward that must survive this window needs a [durable claim](stored-data.md#offline-changes).
- **Results merge** in the order Denied, Failed, Done, NotHandled: the strongest result of all holders is the sender's result.
- **Order per identity** (decided 2026-11-23): one outstanding delivery per subject and holder until its first answer. An ask's wait of 0 lets the holder answer at once when more is queued behind it.
- **Clients emit through a gateway** (decided 2026-11-23). The `event_emit` route has the `realm_actor` scope: the broker binds the calling user into the subject, so the origin is never taken from the payload. A gateway (the panel engine today; any engine can be one, since it needs only the sessions copy) checks that the caller holds the session it names, makes that session the origin, and relays the event still encoded to every holder, itself included through its own inbox. The client asks again with the same occurrence like any sender.
- No events are queued for offline identities, and none are replayed after a server move: cross engine events use plain NATS (decided 2026-11-03). JetStream would add a consumer per holder, because the reader changes with every server move.
- Cross server live effects keep working while the realm is down.

### Routes

Only the stored changes route below has landed (#630). The two event routes belong to 9a.

| Route | Scope | Address | Carries |
| --- | --- | --- | --- |
| engine event | `realm`, `realm_participant` only | `engine.{engine}.event` | `DeliverEvent`: the asks of every sender to this engine's inbox |
| event emit | `realm_actor`, callers `organization_member` | `event.emit.user.{user}` | `EmitEvent`: a client's emit through a gateway |
| stored changes | `realm` | `engine.{engine}.changed` | `Changed<T>` batches and heartbeats from the realm (node 6) |

Use the generated free route parameter from node 6. It encodes an arbitrary engine id as one broker token. The gateway derives the user from the broker binding and checks the named session against the caught-up sessions copy. Results travel on the request reply inbox.

### Lost pushes

Core NATS can lose a push, and an engine's cache would then stay wrong. JetStream is not used here (decided 2026-11-04): a cache only needs the latest value, and an engine needs a read of its demanded keys anyway for first reads and restarts, so JetStream would add consumers, grants, and player data stored in NATS while still needing that read and an outbox.

An engine follows the union of the places its graph demands. It listens for pushes before requesting a snapshot. A place includes a declaration, identity roles and a path. Missing input stays pending until the snapshot covers that demand. A covered place with no row is absent.

* Every follow installs a fresh stream. The snapshot fixes its starting sequence. Buffer pushes during installation and apply each contiguous batch once.
* Every five seconds an idle stream sends a numbered heartbeat. A gap, missed heartbeat, new stream or reconnect starts a fresh follow with current demand.
* Snapshots and pushes include the engine epoch and the contiguous prefix of submissions the realm has decided. Overlay only later predictions. A reply resolves a waiting caller. Coverage removes a prediction. Either can arrive first, and a lost reply can be recovered by sending the same submission again.

After a loss, several steps can arrive as one `Changed(old, new)`, and a value that returned to its old value shows no change. Live reactions already accept this. The realm preserves each journal occurrence for stored handlers and tracks current inputs for maintained rules ([stored-data.md](stored-data.md#offline-changes)).

## NATS JetStream

Short lived data lives on NATS JetStream. This needs NATS 2.11 or newer with JetStream, for per message TTL and per key TTL with expiry markers. The realm creates these resources at startup. A bucket holds one realm only, so realms stay apart by construction and an owner's optional NATS leaf can hold its realm's bucket. All bucket access goes through one function, because the bucket's JetStream domain will differ on a leaf. Engines get read and write rights through a bucket declaration in `transport-routes.yaml`; the realm coordinator alone may create it, and engines retry until it exists.

| Resource | Content | Behaviour |
| --- | --- | --- |
| `sessions_<realm id>` KV bucket, one per realm | one key per session, `<protagonist kind>.<protagonist id>.<session id>`, value `SessionEntry { protagonist; since: Instant; state: held { holder: EngineId; connected: Instant } or vacant { last: EngineId } }` | each session is a lease ([Leases](#leases)): while the protagonist is connected, the holding engine rewrites the key every 20 seconds with a 60 second TTL, so an engine that loses NATS for a while ends nothing; on a quit it writes the session vacant with a TTL equal to its engine kind's vacancy and stops. A vacant session is alive, so a server move or a rejoin takes it over, but nobody holds it (decided 2026-11-25); it names the engine that left it (decided 2026-12-04). `connected` is when the holder's connection began, on the holder's clock, and the later connection holds the session (decided 2026-11-24): a server move works in either join and quit order, and a late write of an engine the protagonist already left never displaces the engine it moved to. `since` is when the session began (decided 2026-11-26): a new session begins at its connection instant, the instant its claim carries, however late its engine sees the join; a session whose key expired while the protagonist stayed connected begins again when its engine writes it back, since the old session ended with the key; a rejoin while the session is vacant and a server move keep it. An expired key ends the session, so a crashed engine's sessions end on their own within 60 seconds, and a protagonist who reconnects in that time recovers the session. The realm keeps no vacancy timers; after connecting to NATS it waits 60 seconds before treating a missing key as ended, so engines can write their keys back after an outage |
| `demand_<realm id>` and `mirrors_<realm id>` KV buckets, one each per realm | what readers demand and the published values ([Demand across engines](#demand-across-engines)) | rewritten every 20 seconds with a 60 second TTL, as for sessions; watched by engines, so they survive realm restarts and outages |

Not on streams: stored data and `Due` (transactions, exactly once, realm owned) and mirrors no reader on another engine demands.

### Leases

A lease is one key of a KV bucket that one holder keeps alive (decided 2026-11-24). Sessions are the first leases; mirrors and demand entries are leases too. One primitive, `Leases<H : Comparable<H>, V>` in the messaging platform, generic over the holder id `H`, keeps every guarantee for all of them:

- **Claim.** A claim returns at once, without NATS, and writes the key held in the background, naming its holder and the instant it was claimed on the holder's clock, with its value; the key is held once that write lands. The caller gives that instant where the claim happens (a session's connection), so a holder that acts on it late still claims at that instant. Every write checks the revision.
- **Newest claim wins.** Whenever a claim reads the key, also after a conflict, it writes over an absent, unreadable or vacant entry, its own, or an older claim; a newer claim of another holder means the key is lost for good. A refresh that conflicts follows the same rule. Claims at the same instant go to the greater holder id. Engines share a machine or run NTP, and two real connections of one protagonist are at least a server transfer apart, so a wrong order needs clock skew larger than a transfer; a claim read more than the skew bound ahead of the reader's clock is logged and counted (`typewriter.lease.claim.ahead`).
- **Refresh.** A held key is rewritten every refresh with the TTL; one that expired during an outage is written again while the holder still claims it. Each write derives its value from what it finds (`LeasePrevious`): an entry the key kept, a key this claim wrote before whose entry is gone (it expired), or none for a first write; a value no holder can read counts as none. A refresh that conflicts and finds the key vacant has lost it for good: a newer claim took the key and let it go, and the holder it took the key from never writes it again. This is a property of every lease, whatever its holders report (decided 2026-11-25).
- **Release.** A release writes the key **vacant**, at its own revision, with a TTL equal to the holder kind's vacancy (decided 2026-11-25). A vacant key is alive, so any new claim takes it over, but held by nobody: listings of holders skip it, while each lease user decides for itself whether a vacant entry still counts (sessions do not; demand may, so a server move leaves no gap). A conflict whose key this holder still holds came from its own write whose answer was lost, so it goes on at the key's current revision, without waiting; a release never writes over another holder's claim.
- **Order.** Calls apply per key in the order they were made; a newer call stops an older claim before its next write, and a claim released before it wrote anything writes nothing.
- **Two halves.** The holder half is this holder's claims (`Leases.claims`, each with its instant, what its first write found and how many lives the key had under it), known at the claim without NATS. The reader half follows key filters (`LeaseStore.follow` over a KV watch): each follow of a filter is reported opened and closed in order with what it reported, so nothing an earlier follow of the same filter reported is taken for the current one; each watch replays the live entries, marks when it caught up, and reports a key that ended with the last entry it saw; a watch that breaks starts over, and a key its new replay leaves out is reported ended. A followed newer claim of another holder makes this holder's claim lose at once, without waiting for its next refresh. The watch is natskt's watch events (fork, since `v0.9.2-typewriter.6`, decided 2026-12-04).
- **Close** stops every write and leaves the keys, so a reloaded holder takes them over and a crashed one lets them expire within the TTL.
- **A conflict costs one read and one write.** Only a failed request waits before it tries again; the NATS client sends a publish again only when no stream answered (natskt fork, since `v0.9.2-typewriter.4`).

## Hot publish

Content is a tracked input. Publishing new content reruns whatever read it; there is no `Republished` event.

- Step data the protagonist sees is a derive over the `Running` row plus the entry. The row stores only moments (`startedAt`), so text is live and a publish updates it in place.
- Subscribed event subscriptions and `Candidate<E>` entries are live across hot publish.
- An identity defined by an entry ends when that entry is removed, and with it every value keyed by it.

```kotlin
@Rule
fun Running<OptionDialogueEntry>.view(who: Protagonist, text: RichText, /* ... */) = OptionView(/* ... */)
```

Typing is a `Tick` handler over `Animating`, a `Live` value that exists only while animating ([dialogue.md](dialogue.md#3-the-dialogue-package)).

## Multiple servers

A server move is a leave and a rejoin. There is no separate continue or follow setting.

| Part | On a server move |
| --- | --- |
| Session | kept (the Minecraft session id is the player UUID) |
| Live effects in flight | one shot effects sent from another engine during the move gap are lost; state is not, because stored data is in the realm and `Added<H>` sends holds again. A session emit reports `Failed("no_response")` |
| Mirrors | `Removed` then `Added` with `because = Tracking`; tracking restarts on the new engine |
| Stored derives over mirrors | keep their last result |
| Holds | `Removed` on the old connection, `Added` on the new one; derives rerun |
| `Runtime` objects | closed with their creator, re-created through `Added<H>` |
| Running steps | follow the step entry's `onRejoin` ([interactions.md](interactions.md)) |

While a protagonist is away, live handlers simply do not apply because their parameters cannot be resolved.

## Checks

All checks form one list. Errors block publication; warnings and info never block. Findings show on the causing field or entry, with quick fixes where possible. Extensions add checks through the same `RealmCheckProvider`.

**Build time (KSP)**

- unresolvable handler parameters
- key fields that are not identities
- live access in wire verdicts, or two live anchors
- command nodes whose event fields do not match the path arguments
- incomplete capability implementations
- Kotlin exhaustiveness

**Realm while editing** (existing `RealmCheckProvider`, computed through the query graph)

| Level | Finding |
| --- | --- |
| error | formula type errors (unhandled union kinds, non exhaustive `when`) |
| error | formulas needing engine or stored data in realm run fields |
| error | keys not fillable from scope |
| error | `dynamic()` cycles |
| error | derive cycles |
| error | unfinished migration inputs |
| error | failing migration dry runs |
| warning or error | a [domain](domains.md) value no engine reports (`KnownIds`): a warning while no engine has reported the type, an error once one has (always a warning for `OpenDomainValue`) |
| warning | tied allow and deny priorities |
| warning | tied hold priorities for the same hold type, holder, and key |
| warning | live handlers on `Changed<T>` when T can change offline |
| warning | stored derives reading mirrors |
| info | mirrors always tracked because of a handler |
| info | `All<T>` of a mirror that changes often, since it publishes every key across engines |
| info | formulas reading polled values |
