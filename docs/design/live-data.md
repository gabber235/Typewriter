# Live data

How Typewriter tracks state that lives on an engine (health, position, region, audience membership), routes it between engines, and keeps working when a protagonist moves between servers. Stored, saved data is in [stored-data.md](stored-data.md). Events, handlers, and parameter resolution are in [events-and-handlers.md](events-and-handlers.md). The primitives on one page are in [overview.md](overview.md).

## Live data never notifies

Engine state (a player's health, the block under their feet) has no change signal of its own. Typewriter never asks the engine to notify it. Instead, ordinary handlers turn live state into tracked values, and everything downstream (formulas, derives, events) recomputes from those tracked values automatically.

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
| `Live` | no | while demanded | no (a new value replaces it) |
| `Runtime` | no | with whatever created it | yes |

`Runtime` objects (mutable, local, such as an NPC activity) are covered in [interactions.md](interactions.md#runtime-objects).

### Generic mirrors

When the value type alone says what a mirror means, the mirror needs no record of its own (decided 2026-11-05). Core has one generic `Live` type, and an alias declares it without adding a type. So `Position` is one type, whether stored in content or read live.

```kotlin
data class Mirror<K : Identity, V : Any>(@Key val key: K, val value: V) : Live

typealias PlayerPosition = Mirror<Protagonist, Position>
typealias NpcPosition = Mirror<Npc, Position>
```

Each combination of type arguments is a live type of its own. A bare value keeps its own record, and KSP refuses a mirror of one, because `Health` and `Hunger` would both be `Mirror<Protagonist, Double>`. So does a value used twice (main and off hand are both `Item`) and a mirror with several keys (`InRegion`).

- **The alias declares the mirror to formulas.** Its reader is generated beside the alias, still named after `V`. The Realm checks formulas, so the alias must stand in a part the Realm loads. That is the common part, and a capability part when an engine of the deployment bundles the capability. The Realm never loads an engine part, nor a part that needs a plugin. Only the common part is on every Realm, so an extension declares its alias there, and an alias in any other part of it is an error. An alias over a type of a capability is declared by the capability itself, as `PlayerTargetBlock` is.
- **A writer returns the alias**, in whatever part it runs. A rule that returns a bare `Mirror<K, V>` is an error that gives the alias to declare, so a mirror cannot be written that no formula can read.

### Writers

A mirror is written by handlers that return it. The handler's return type tells KSP which mirror it produces.

A writer copies a small engine property, so it runs on the owner thread at tick end, in step 2 of the [tick pipeline](events-and-handlers.md#tick-pipeline), and only for demanded keys (decided 2026-11-04). This copy is the mirror; there is no separate live copy. A writer runs once per tick and key, however many of its events fired, so at most one `Changed` per tick follows from how it runs. Anything computed belongs in a derive over the copy, which leaves the owner thread. An engine with no tick, such as the panel engine, runs writers on its one recheck worker, so they never overlap.

```kotlin
// A tiny value: one writer, polled every tick while demanded.
@Rule
fun Tick<EveryTick>.health(player: PaperPlayerState): Health = Health(player.protagonist, player.health)

// A big value: a slower poll, plus the events that change it. The inventory Basic ships is polled every tick, so this only shows the form.
@Rule fun Tick<EverySecond>.inventory(player: PaperPlayerState) = player.inventoryMirror()
@Rule fun InventoryClick.inventory(player: PaperPlayerState) = player.inventoryMirror()
@Rule fun PlayerDropItem.inventory(player: PaperPlayerState) = player.inventoryMirror()
```

A writer only reads, so it takes `PaperPlayerState`, what a player is like now, and never `PaperProtagonist`, which can act on the player. A provider of such a reading says `sampled`; one that can act says `effectful`.

| What a writer may not do | Refused by |
| --- | --- |
| suspend, take `HasChat`, take a `Live` or `Stored` value | the build |
| return `null` when its event and parameters do not name every key | the build |
| be a `Live` record with a `var` property | the build |
| reach an effect, a live value or a stored value through a provider | the engine, when it links the writer |
| be slow, act through something it finds in its body, or keep a value that changes later | nothing; keep the body to copying a value |

Several events about one key in one tick are one run, with the last event. When two writers give the same key, the later event decides. Each writer runs on its own, so one that fails is reported once and holds up no other value.

Phase decides which value a reader sees. A writer in the Unit phase (after the event was allowed) records the post event value; verdict handlers on the same event still see the pre event value.

Returning `null` means there is no value for that one key; the other keys of the same identity keep theirs. A handler that asks for it is skipped.

### First read

A tick writer also gives the first value (decided 2026-11-04): when a key becomes demanded, core runs the writer once, whatever its poll rate. So no separate first read handler exists. A tick writer is the default, since a poll cannot miss a change that fires no event, such as another plugin's `setHealth`. Event writers are for a big value, as above, or a value only an event carries; a mirror with only event writers has no value until its event fires, and a reader is told so instead of waiting. The first value starts tracking, so its `Added<T>` carries `because = Tracking`.

### Added, Changed, Removed and Because

Mirrors, stored values, and watched formulas all emit the same lifecycle events: `Added<T>`, `Changed<T>(old, new)`, `Removed<T>` (decided 2026-11-04). `Added` and `Removed` carry `because: Because`, and `Changed` is always a real change:

| `Because` | Meaning | Examples |
| --- | --- | --- |
| `Value` | the value really appeared or vanished | the player entered or left a region; a derive started or stopped returning a value; a stored value was written or cleared |
| `Tracking` | tracking started or stopped | join, quit, server move, connection closed, first or last reader |

A handler sees both, and `because` lets it filter. Owed state reacts to both on purpose, so it also acts at join. Stored only handlers run on the realm and only ever see `Value`.

```kotlin
@Rule
fun Removed<InRegion>.leftArena(chat: HasChat) {
    if (because == Because.Value) chat.send("You left the arena")
}
```

### Whose values

A handler hears a value change whoever or whatever it belongs to, also while no player is here. Who owns a value is its first key that is an identity:

| Owner | Example | Heard for |
| --- | --- | --- |
| A player or a session | `Health(@Key player)`, `Shown<PlayerWeather, Weather>` | Everyone on this server |
| The server | `Watched` of a formula without a player, `ShownHere` of a thing of the game without a player | This server, once |
| An entry | `GateOpening(@Key gate: ResourceIdentity<GateEntry>)` | Every published entry of that type, once on each server |

```kotlin
@Rule
suspend fun Changed<GateOpening>.creak(gate: Candidate<HeavyGateEntry>) { /* runs for this gate, also with nobody here */ }
```

- **A `Candidate` narrows it.** The handler above follows heavy gates only, so the opening of another gate is not even worked out for it. With `Candidate<HeavyGateEntry>?` it hears every gate, and gets null for the others.
- **A handler that also takes something of a player**, such as a chat, runs once for each player here that the book of its entry applies to.
- **An entry that is no longer published** removes its value with `because = Tracking`.
- **A stored value** whose keys are only entries, or other things that never come and go, is heard on every server for all its rows. Its `owner` is null there, and the value itself names its keys.
- **A creator variable has no type in Kotlin.** Its changes are followed with a [Variable Event](stored-data.md#reacting-to-a-variable), or by an entry of an extension with a formula field that a handler watches.
- **What cannot be listed is not heard**, such as a live value whose first key is one thing of a variable with fields.

### Equality, rate, and threads

- Equality is defined by the mirror type, so a record chooses its own precision. A `Mirror<K, V>` uses the equality of `V`, so every small move of a `PlayerPosition` is a change. That cost is not measured.
- At most one `Changed` fires per mirror and identity per tick; the last value in the tick wins.
- Writers run on the thread that owns the identity. Other threads read the last committed value without a thread hop.
- Someone who leaves and comes back is a new arrival, also inside one tick: their mirrors are `Removed(Tracking)` and then `Added(Tracking)`, even when the new value equals the old one. A sample taken before they left is dropped.
- A miss on the owner thread runs the writer inline, also for a verdict or a formula nothing read before. Only that thread does this; a worker never touches the platform to fill a miss. A handler on a worker that misses waits for the next tick end, which is the one owner visit in the chain limit; it is never silently skipped (decided 2026-11-04). A key whose subject is held on another engine follows [Demand across engines](#demand-across-engines).

### Reading a mirror in a formula

Every `Live` type generates a reader, by the same rule as a `stored()` reader (decided 2026-11-04). KSP generates a `live(...)` call from the type, and the keys become parameters filled from scope:

```kotlin
data class Health(@Key val protagonist: Protagonist, val value: Double) : Live
live("health", keys = { protagonist: Protagonist }, value = Double)
// health(protagonist): Double

data class InRegion(@Key val protagonist: Protagonist, @Key val region: ResourceIdentity<RegionEntry>) : Live
live("inRegion", keys = { protagonist: Protagonist, region: ResourceIdentity<RegionEntry> }, value = Boolean)
// inRegion(protagonist, region): Boolean
```

```
health                        // short for protagonist.health, an error where nothing is called protagonist
it.protagonist.health         // a dot call fills the first key
inRegion(arena)              // a key scope cannot fill is an argument, here an entry by its name
health.all                    // every key, on every engine
health.orNull                 // null when there is no value
```

- **Shape:** one `value` field gives that value, several fields give a record (`location.x`), keys only gives `Boolean` (does the value exist).
- **Everyone:** `health.all` is a list of the records, so each says whose it is: `health.all.any { it.protagonist != protagonist && it.value < 5 }`. It needs nobody in scope. While one value is still loading, the list has no answer. Every value in it is demanded. A `Mirror` has no `.all` yet: it is no type of the catalog, so a formula has no name for its records.
- **Whose value it is:** a key that is left out is filled by name and type, as the key of a variable is ([formula-language.md](formula-language.md#one-way-to-call)). So `health` alone reads the `protagonist` of the chain or of the field, and in a chain with only a `killer` and a `victim` it is an error and `victim.health` works. The key of a mirror has no name of its own, so it is called after its type: `protagonist` for a `Mirror<Protagonist, Position>`. Built with the chains of node 11 and not merged. V1 fills a key by its type alone.
- **Name:** a `Mirror<K, V>` reader is named after `V`, so `Mirror<Protagonist, Position>` gives `protagonist.position` and `Mirror<Npc, Position>` gives `npc.position`.
- **Read only:** there is no `Settable`, since a mirror has one writer.
- **Engine only:** a reader also takes `engine` from scope, so a formula on the realm, such as a durable event's `Changes`, gets a normal resolution error.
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
- book conditions: every published book's condition, for every held protagonist (`HeldBookConditions`); a plain value condition reads no formula, so it holds no formula input open ([book-composition.md](book-composition.md#conditions))
- handlers on `Added<T>`, `Changed<T>`, `Removed<T>`, gated by their other parameters and by `Candidate` keys
- session presence: the sessions of each protagonist a session event handler could run for ([Session presence](#session-presence))

A one shot handler parameter pulls once (running the writer if missing) and does not subscribe. Producing handlers run only for identities with demand; KSP knows which mirror each handler produces from its return type.

### Keyed derives

A computed mirror is a derive over a copy, with one graph node per demanded key (decided 2026-11-04). A derive parameter named like a `@Key` of the result is filled from the demanded key, so a producer never lists its keys:

```kotlin
data class InRegion(
    @Key val protagonist: Protagonist,
    @Key val region: ResourceIdentity<RegionEntry>,
) : Live

@Rule
fun Tick<EveryTick>.position(player: PaperPlayerState): PlayerPosition =
    Mirror(player.protagonist, player.position)

@Rule
fun PlayerPosition.inRegion(region: RegionEntry): InRegion? =
    InRegion(key, region).takeIf { region.contains(value) }
```

This example is a sketch and cannot be built in V1. A live rule takes only identities and live values, so it gets the identity of the region and cannot read the fields of that entry. Audience membership does read its entry, with a `ComputedLive` inside engine core, and an extension cannot write one like it, because what it reads is internal. `RegionEntry` and `InRegion` do not exist and belong to node 22, which has no rough design yet. What works in V1 is a Formula Audience whose criterion asks whether a `Box` or a `Sphere` holds the player's position, with a Trigger Audience below it for entering and leaving.

The check runs on the worker and reruns only when the position changes. Entering and leaving a region is `Added<InRegion>` and `Removed<InRegion>`; there are no separate enter and exit events.

### Demand for subscribed sources

Every source, plain or subscribed (`Tick<S>` and other real events with a subscription, see [events-and-handlers.md](events-and-handlers.md#writing-a-source)), uses the same demand, per key (decided 2026-12-04). A key is the event's subject and subscription (`EventKey`), so only the keys that currently have a runnable handler are active. A published entry is known by its id and use: an edited one keeps its key, and `toServe` tells the source of it again. The engine opens a source before its first wanted key, tells it each net change in graph order, and closes it after the last key's grace:

```kotlin
interface Source<E : Event, S : Any> : EnginePart {
    fun open(sink: Sink<E>): Serving<S>
}

interface Serving<S : Any> : AutoCloseable {
    fun changed(toServe: Map<EventKey, S>, closed: Set<EventKey>)
}
```

The same key names what an engine wants of the others ([Demand across engines](#demand-across-engines)).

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
    @Key val trigger: ResourceIdentity<NearbyTriggerEntry>,
    val npcs: List<Npc>,
) : Live
```

A parameter that exists only in code uses one wider mirror, and the handler filters it.

## Derives with a Live result

A maintained `@Rule` uses its result type to select a policy. `Stored` is saved, and `Live` is a computed mirror (demand driven, never saved). The `Stored` form is in [stored-data.md](stored-data.md). A value that several entries want at once, such as a sidebar, has layers: see [overrides.md](overrides.md#things-of-the-game).

Derive inputs are tracked; incrementality comes from read tracking and early cutoff (an unchanged result stops propagation).

### Stored derives over mirrors

A stored derive that reads a mirror keeps its last result when the input vanished with `because = Tracking`. So what it stored about a player, such as their last world, stays while they are offline. A stored derive that reads mirrors cannot run offline. A warning in the realm about that is designed and not built.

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
- **On change.** Watched formulas and `Live` derives live in the graph. Step 2 of the [tick pipeline](events-and-handlers.md#tick-pipeline) hands the changed values over, and the worker marks what depends on them, recomputes only that, and stops where a result is unchanged. Results become visible together as one revision, then lifecycle events queue chains. If it is still running when the next tick ends, those changes merge into the following one, so a slow formula delays derived values and never the game. A derived value then skips the ticks in between, and its lifecycle events tell only the values it settled at. A handler that reads meanwhile does see the newest samples. Where it needs a criterion that is not worked out for them, a second worker works it out once for everyone who asks at that moment, and the handler suspends. A slow criterion there delays other handlers that need one that is not current, and nobody else. A handler that waited decides on samples of one tick, and starts over when the publication, a session or stored data changed meanwhile. A key without a value yet is the exception: it is written at once, since a reader may wait for it. An engine without a game tick rechecks when inputs change; the plan decides how often.

A watched formula is a mirror (decided 2026-11-04), so it needs no event of its own. Demand, equality, seeding, and `Because` all come from mirrors:

```kotlin
data class Watched<T>(
    @Key val at: BoundPath<out Var<T, *>>,
    @Key val subject: Identity,
    val value: T,
) : Live

@Rule // a real change, so old is never null
suspend fun Changed<Watched<Boolean>>.start(entry: Candidate<FormulaEventEntry>) {
    if (new.value) entry.fire()
}
```

- A condition becoming true is the Boolean case. A trigger can fire whenever a formula's output changes and receives the old and new value. A stored change when a variable crosses a line belongs to a [Variable Event](stored-data.md#reacting-to-a-variable), which misses no crossing. A watch sees only what an observer sees.
- `Added` fires once every input has a value. `Removed` fires when a watch ends or an input loses tracking, with `because = Tracking`, so a quit never looks like a real change:

  ```kotlin
  // protagonist.inRegion(arena), then the player quits
  Removed<InRegion>(because = Tracking)
  Removed<Watched<Boolean>>(because = Tracking) // not Changed, so a trigger stays quiet
  ```

- A trigger handles `Changed` only, so a formula that is already true at join does not fire; handling `Added` too is an "also at join" option. A crossing while offline is missed; when it must arrive, use owed state ([stored-data.md](stored-data.md#offline-changes)).
- Like every mirror, at most one `Changed` fires per tick, so a flip and back inside one tick fires nothing. Legacy `FactChangeEventEntry` watched every change.
- The handler takes one `Candidate`, and watches the one field of that entry that is a formula of type `T`. KSP refuses an entry with none or with several. A formula that reads its event has nothing to read while nobody asks, so it is never watched. Two paths to the same place that expect the same type are one key.
- A field whose context has a `protagonist` is watched for each protagonist here, any other once for the engine. A Formula Event has one, so it starts once for each player here, also when its formula reads only what everyone shares. Use a Variable Event to start something once for a shared variable.
- Only formulas that read `now` recheck on a timer. `Watched` stays one mirror per subject, and computing is shared underneath by what a formula reads ([formula-language.md](formula-language.md#what-a-formula-reads)).

PlaceholderAPI is planned as a provider function (`context(engine: Engine) fun papi(name: String)`) backed by a `Tick` mirror that is polled only where a formula uses it. It is not built and cannot be written today: a provider function can take only `FormulaCall` in `context(...)`, and the key of a mirror must be an identity, so not a name. A value of another plugin for each player, such as a balance, is an ordinary `Live` record: `data class Balance(@Key val protagonist: Protagonist, val value: Double) : Live` in the common part, and its writer in the part that uses the plugin. A formula reads it as `balance`.

## Audiences

Audience entries stay their own entry system: trees, enter and leave, children. There is one formula audience (decided 2026-11-04), and one running audience that is in while one of its steps runs ([interactions.md](interactions.md#lifetime-running-audiences)). Its criterion runs per protagonist on that protagonist's engine, and membership is a mirror. Objectives are not built. They belong to node 23, which has no design yet. The intent is entries of their own for display, tracking and progress, with formulas over stored values as their criteria.

```kotlin
data class AudienceMember(val protagonist: Protagonist, val since: Instant, val here: Boolean)

interface AudienceContext {
    val protagonist: Protagonist
    val engine: Engine
    val considered: List<AudienceMember>
}

data class FormulaAudienceEntry(
    override val children: Set<Ref<AudienceTree.Parent, AudienceEntry>> = emptySet(),
    val criterion: Var<Boolean, AudienceContext>,
) : AudienceEntry

data class InAudience(
    @Key val protagonist: Protagonist,
    @Key val node: ResourceIdentity<AudienceEntry>,
) : Live

data class Members(@Key val node: ResourceIdentity<AudienceEntry>, val value: List<AudienceMember>) : Live

data class MayEnter(
    @Key val protagonist: Protagonist,
    @Key val node: ResourceIdentity<AudienceEntry>,
) : Live // they can take a place in the node, so they are in its `considered`

interface AudienceEntry : Entry {
    val children: Set<Ref<AudienceTree.Parent, AudienceEntry>>
    @As(Parent::class) val parents: List<AudienceEntry> // computed from children in published content
}

@Rule
fun AudienceEntry.inside(
    protagonist: Protagonist,
    @From(Parent::class) inParents: List<InAudience>,
): InAudience? = ...   // reads criterion() in its body
```

The rule `inside` shows the idea only. In V1 engine core works membership out itself (`AudienceMembership`). `@As`, `@From` and a live rule on an entry are not built.

```
health > 5                                                                      // this player
considered.take(5).any { it.protagonist == protagonist }                        // first 5, whole network
considered.filter { it.here }.size < 20                                         // this server only
spawn.members                                                                   // everyone in spawn, also on other engines
spawn.contains(it.protagonist)                                                  // one key read
```

- A criterion is one kind of formula, so it can read anything a formula can: stored values, mirrors, also a mirror on another engine. A read that crosses engines costs publishes; an `info` finding that flags this is designed and not built.
- `considered` is who can take a place: every game session on the network at a root, otherwise the members of its parents. Panel users take no place. `here` means this engine holds their session: the engine that reads works it out, and it is never sent.
- The engine that holds a player decides whether they can take a place (`MayEnter`) and whether they are in (`InAudience`). `considered` and `members` list those values of every engine, so one player who enters or leaves sends one row, and only while something reads that audience.
- A player held by two engines during a move is listed once, where they connected last. The move is no leave.
- An engine that cannot reach the others has no answer for `considered` and `members`, since a list of its own players only would hand out places that are taken.
- `since` stands on `AudienceMember`, beside `InAudience` and not in it (decided 2026-12-23), so `inAudience(spawn)` reads as true or false and equality never sees a time. The engine that holds the player keeps it.
- In `considered` at a root, `since` is when the session began, also after a move to another engine. Everywhere else it is when the owning engine first saw the player in the audience, without having seen them leave since.
- `since` stays while the player remains inside: when a value the criterion reads changes, while one is loading, when the audience is renamed or its criterion edited, and while nothing reads the audience. A leave the engine sees, a new session and taking the audience out of the publication each end it, and whoever comes back enters anew.
- An audience nothing reads is not computed. So someone who leaves and returns in that time keeps the earlier `since`, and someone who entered then counts from the first read.
- `considered` and `spawn.members` list the longest there first. Players with the same `since` keep one order on every engine.
- `considered` exists only in a criterion. `spawn.members` is a reader usable in any formula. A criterion reading its own node's members, even through other nodes, is an error at publish.
- That error stands on the criterion that closes the loop. It follows what each checked criterion names: other audiences, definitions, and up to the parents, since being in a child takes being in its parent. An entry type says that its formulas decide its live values with `DecidesLive`, and a relation says that the second end needs the first with `LiveNeeds`, so a text that only shows the members of its own entry is no loop.
- An audience reached through a field of another entry (`quest.audience.members`) is not followed at publish. If that closes a loop, nobody is in the audience on the engine, since a live value that needs itself has none.
- `spawn.contains(protagonist)` is a plain definition over the `inAudience` key read: it reads one key, so it does not publish everyone. It replaces `InAudienceFact`.
- Engines can disagree for a moment on a shared cap such as "first 5"; they converge as `sessions` and `InAudience` arrive.
- A node is a root when it has no parents. Otherwise it needs at least one parent holding the protagonist, as in legacy (decided 2026-11-04).
- Legacy `inverted` becomes `not` in the criterion: a child under an unmet parent stays out either way. The 18 legacy filter entries (Criteria, Cron, Region, HoldingItem, ...) become formulas through the importer.
- A child recomputes when a parent's membership or the published links change. A branch nobody reads is not computed.
- A parent removed with `because = Value` removes the child with `because = Value`, and a quit removes both with `because = Tracking`.
- There is no offline last known audience.

Enter and exit triggers stay separate entries: `TriggerAudienceEntry(onEnter, onExit, fireOnJoin = true)`. Both are lists of the same [links](events-and-handlers.md#starts-and-what-can-be-linked-to) a chain has, with a condition and values (built and not merged; in V1 they are plain references), and they give the player as `protagonist`. No link leads to such an entry. Like legacy, enter fires on every join by default. Exit fires only on `because == Value`, so quitting or moving servers does not count as leaving.

An [Override](overrides.md#by-itself-or-under-an-audience) can hang under an audience, and is then in force for who is inside. A sidebar works the same way. When several want the same thing, the priority decides.

### Demand across engines

A reader may demand a value without holding its subject. A remote occurrence rule declares its source interest from its handler plan, even when its engine lacks the source class. Combine authorized remote and local keys before notifying `Serving`. Release only after the last interest ends. Distinguish source interests from mirror reads. An occurrence that fires twice must arrive as two observations, even when its data is equal. Control local platform outcomes on the source engine only.

Demand crosses engines through one KV bucket per realm, replacing `Indexed`. A reader anywhere creates the demand that publishes a mirror, for one key or for every key of a type.

```
observations_<realm id>    <kind>.<topic>.<item>.<service>.<run>

producer    what a running engine can produce, and how far it is with the publication
interest    one thing a reading engine wants: one value, every value with some keys, or the events about a subject
mirror      a producer's answer: present(value, since) | absent | complete | following(watches) | ...
```

- **Who wrote it.** The broker lets a service write only keys with its own service token. A row counts under the service that wrote the engine's producer row, and an engine two services claim is believed for neither. The run token gives each start of an engine keys of its own, so a late release of the earlier run removes nothing of the next.
- **Freshness.** Only the producer row is a heartbeat: every 3 seconds with a 10 second TTL. Every other row counts while its engine's producer row lives, so one silent engine takes all its answers with it and quiet values cost no traffic.

- **Leases.** Readers and producers keep their own rows. Vacate on normal release and expire on lost contact using the existing lease rules. Match the activation and current claim before admitting a value. End tracking on a move and discard stale writes. One producer releasing its row cannot remove a different producer’s answer. Key independent connections by session. A singular read needs one unambiguous owner or an explicit domain aggregation.
- **Reader.** A watch on the key pattern delivers current values, then updates, and sets them as `TrackedGraph` inputs. A current producer reports an explicit `absent` while it still serves a key whose value has disappeared. Only a transition from present to absent under that same claim is `Removed(Value)`. A vacancy, deletion, expiry or change of claim ends tracking. Remove any previous value with `Removed(Tracking)`. A new producer starts fresh. Guard writes and deletes by row revision so a late release cannot erase a replacement. Prove a move never triggers an audience exit.
- **Producer.** Every engine watches the interest rows. A wanted key this engine can produce becomes necessary here, exactly as if a local reader had asked.
- **Rate.** Start remote display reads at four updates per second with the latest answer. Measure interaction latency before choosing a separate preview budget. Render local gestures and clocks locally. Gameplay reads on the producer keep tick precision. Never reconstruct recordings or a trace from this stream.
- **Browser.** The panel engine is the reader. A tab uses [authorized watches](panel-engine-communication.md#two-way-editing).
- **Which reads cross** (decided 2026-11-04). `All<T>` of a mirror always means every engine; there is no local variant until a reader needs one. A key read crosses when its subject is not held here. A query without a subject, and a value whose keys name only content (`Members`), does not cross, because each engine has its own. Live identities and traits never cross, because they have no wire form, and stored values come from the realm. A mirror with a live identity as a key or value has no wire form either, so it stays on its engine: `All<NpcPosition>` is this engine's NPCs, and `NearestNpc` of a protagonist on another engine has no value.
- **One shot read of a key on another engine** (decided 2026-11-04). An after handler writes the demand and waits up to 1 second for the value, only on a miss (the plan measures this limit). A subject with no session skips at once; a value that does not arrive skips the handler and is logged. A verdict never waits, so KSP rejects a verdict with a non nullable mirror or stored parameter keyed by a field other than the subject; with `Health?` a miss is `null` and the verdict says what it means. A verdict that needs a value every time reads `All<T>`. The demand entry lives out its TTL unrefreshed, so a read soon after is a hit.
- **Since.** An answer says since when its value holds: as its producer tells it, or else since its owner's session began. Reopened demand never resets it, and a server move does not for a value that dates from the session. Times are compared in milliseconds, as they are sent, so every engine has one order.
- **Events from elsewhere.** `watchElsewhere` follows a plain source of a `SharedEvent` on another engine. It names a subject. A source that also needs a subscription cannot be opened with a subject alone. The producer uses the source's own key policy, including one global key when the source observes all players together. It confirms the watch only when it serves a matching key.
- **Occurrence delivery.** The source sends each allowed occurrence directly to the reading engine with its id and the watches it knew at the time. Repeating a batch delivers it once. A later watch hears nothing from that batch. Closing a watch discards queued events and releases demand. The receiving engine verifies the source run and the claims on the subject. An engine can speak for itself without a player session.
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

- It clears its live state for the protagonist as if the player had never joined: mirrors keyed by the protagonist, running steps, queued chain starts, and session values.
- It asks the realm to [purge the subject](stored-data.md#purging-a-subject), so stored values go too. This is a [wipe](stored-data.md#resetting-a-player), not a reset, since a requirement could keep a value from the run before.

The framework starts the next requirement once every listener returned, and Paper fires the event on its main thread, so the listener cannot wait there for the realm. It hands the event a future with `await` and completes it once the purge committed. The harness starts the requirement after that, and Paper's main thread never waits. The listener lives in the game bridge, an extension that only the test Paper loads.

## Engines and traits

An engine runs published content through extensions ([../vision/engines.md](../vision/engines.md)). None of the primitives is Minecraft shaped, so the same model serves Paper, the panel engine, and future engines.

- `Tick` is a capability, not core.
- Tracked inputs for formulas and derives are an extensible set of sources (the panel engine tracks draft content).
- A lifecycle handler that asks for a trait runs per live connection of the player (a Minecraft session, a browser tab), not per server.
- Engines share stored state only through the realm; cross-engine events travel directly between engine inboxes in 9a (see Routing); interactions do not span engines.

### Live capability traits

An engine provides live traits for its identities, such as `PaperProtagonist : HasChat, CanMove, CanBurn, ...`. A trait gives live access and effects (teleport, packets, inventory). Traits are small, one per capability (`HasChat`, `HasPotionEffects`), so handlers combine them; there is no large trait such as `Living`. Optional capabilities are plain Kotlin type checks.

A handler asks for one parameter per trait, ECS style. Parameters of the same identity kind refer to the same identity; typed roles (`@As`, `@From`) split them when an event has two.

```kotlin
@Rule
fun SwapHands.heal(health: HasHealth, inventory: HasInventory) = ...
```

Capabilities declare their formula functions as interfaces that engines implement; see [formula-language.md](formula-language.md#members-and-providers).

Where a handler runs, threads, wire verdicts, live anchors, and cancelling follow the parameter types; see [events-and-handlers.md](events-and-handlers.md#where-a-handler-runs).

## Routing

Approved in the [implementation plan](live-gameplay-and-editing.md). Delivery between engines, watches and panel actions are in V1 (#649, #670, #671). A step of a chain that goes to another engine is built with node 11 and not merged ([build graph](build-graph.md)).

The realm decides stored commits, pushes demanded changes and fires due work. Engines manage session, mirror and demand leases. Direct live actions can continue during a realm outage while transport, the active publication and the required authorization remain available. Refuse work that needs fresh realm authority.

**Choose the destinations once.** Read `HoldersOf(subject)` and the matching session claims at one graph revision. A cold follow means loading. A vacant session has no holder. A specific player action names the selected Minecraft session, an engine action names its engine, and a view action names the registered view in its tab. If a single action is ambiguous, ask for a specific target. A step of a chain is different, since nobody is there to ask. When a link fills in a player this engine does not hold, the step goes with the values of the chain to one holder of that player, never to all. The one that has held the player longest is asked first, and the next only after `NotHandled`. That order is provisional until account linking. When this engine holds the player too, the step stays here. The engine that gets the step reads the book and the condition of the entry when it arrives there, with the publication it has then, and answers `NotHandled` when it does not have the entry. The condition and the values of the link are read before, on the engine it leaves. When no engine holds the player, that way ends and the ways beside it go on. A protagonist notification can fan out to the fixed set of eligible holders, once per engine. Explicit per session operations keep each session separate. Return one outcome per intended destination. No holders gives `NotHandled` once known. Never add a new holder after success or uncertain execution.

**Live work ends with its connection.** An emitted or sent event is for the connections its subject had when they were selected. When one quits, moves or connects again before the rules start, the event is dropped, also after a tick or a permission check. The same goes for everything a waiting rule then starts about that player: `emit`, `send` and links. It never follows a player to the next connection. Code that already runs is not cancelled. Use owed state ([stored-data.md](stored-data.md)) for what must still arrive.

- An event for several sessions of one engine is one delivery there. When one of those sessions is replaced, that engine refuses the event for all of them.
- Session lifecycle events and what they start about the same subject still run on the engine the player left. Events about nobody or about an engine have no connection to lose. A source verdict stays inline.
- A rule that runs on two engines and emits about somebody else makes two events. They are not merged, also when they are equal. For one effect, send to one selected target.

**Protect each attempt.** A stable engine id survives restart. Add an activation id for the lifetime of the inbox and its in memory occurrence table. Publish it with held claims and make it discoverable for engine targets. Include a fresh claim incarnation on reacquisition. Session start, connection time and the stored outbox epoch all outlive some of these changes. Before admitting work, check realm, authority, expected activation, claim, target, type, decoded subject and required publication. Reject an expired request. Capture the execution content used by the chain. For a tool command also check its current use and revision at the effect. Do not silently run an action against another player or publication.

**One request and reply protocol.** Give the originating click a stable occurrence id. Bind it to the verified caller, payload and frozen destination set at the gateway and each inbox. Join duplicates to the first in flight execution. Reject reuse with different input. Keep final answers until all valid retries expire. Use an absolute bounded deadline with clock margin and refuse new work before dropping any still valid deduplication record. A running answer means admitted. Retry a lost exchange only against the same activation, with backoff. Preserve order per sender, subject and destination through initial admission. Keep the existing local order and start merging rules. Unrelated subjects can proceed. A gateway restart also loses memory. Bind the request to its gateway activation before the first send and reject replay on a replacement, including a tab retry after reconnect.

**Outcome.** An explicit refusal before any possible acceptance is safe to show. After a lost first answer, a changed incarnation, missing evidence or elapsed deadline gives `Unknown` even if a new holder says it has never seen the id. Never automatically repeat such an effect. If a positive refusal proves that no attempt could have run, refresh the target and let the caller deliberately retry. A known result can be recovered by its receipt. A reply timeout cannot cancel arbitrary code. Gameplay effects use transient transport. A saved obligation requires a realm transaction, and a world effect outside that transaction still needs reconciliation. No automatic replay for offline targets.

**Sources and actions.** A Paper source decides synchronously on Paper. After that decision, send portable observations to engines with a matching active source subscription, including remote only consumers. Only allowed, portable observations can leave the source. Registration requires permission and never lends a remote live trait or revises the source verdict. Resolve parameters at the receiving engine. Missing local traits still skip. Forward before the local after handler fast exit. Suppress loops and avoid a second run for a local subscriber. System session lifecycle events retain their existing placement. An explicitly emitted action goes to its destination even with no matching subscription and can return `NotHandled`.

### Routes

Use `services/protocol/transport-routes.yaml`, generated grants and encoded free segments. No engine id rewrite. All of these exist.

| Route | Scope | Purpose |
| --- | --- | --- |
| `engine.{engine}.event.service.{service}` | Realm service | What the rules of another engine send. The broker binds the sender's service |
| `engine.{engine}.action` | Sent by the realm's host only | What a panel user asked for. The panel engine checked the user and the tab |
| `event.emit.user.{user}` | Realm actor | User bound client action, session checked by the panel engine |
| `view.watch.user.{user}` | Realm actor | Opens, renews and closes the views of a tab, checked by the panel engine |
| `view.changed.user.{user}` | User restricted receive, the panel engine publishes | What those views show, with the tab, the view and a sequence |
| `engine.{engine}.observe.service.{service}` | Realm service | Occurrences of a source, sent to an engine that watches it |
| `evidence.read.user.{user}`, `engine.{engine}.evidence.service.{service}` | Realm actor, realm service | Decision history |
| `engine.{engine}.changed` | Realm | Existing stored batches and heartbeats |

An engine asks for permission exactly for what arrives as an action. An event names its origin on the word of the sending engine: it is recorded and permits nothing. An inbox keeps the occurrences of each service apart, so no service can join or block an event of another. An engine is trusted with the events its own rules send.

A reply goes back to the caller. A view instruction follows the registered tab and waits for its acknowledgement when a result matters. A broker user grant alone cannot distinguish two tabs of the same user. The panel engine and the view check the intended registration. Never use a reply address as proof of identity. See [two way editing](panel-engine-communication.md#two-way-editing).

### Lost pushes

Core NATS can lose a push, and an engine's cache would then stay wrong. JetStream is not used here (decided 2026-11-04): a cache only needs the latest value, and an engine needs a read of its demanded keys anyway for first reads and restarts, so JetStream would add consumers, grants, and player data stored in NATS while still needing that read and an outbox.

An engine follows the union of the places its graph demands. It listens for pushes before requesting a snapshot. A place includes a declaration, identity roles and a path. Missing input stays pending until the snapshot covers that demand. A covered place with no row is absent.

* Every follow installs a fresh stream. The snapshot fixes its starting sequence. Buffer pushes during installation and apply each contiguous batch once.
* Every five seconds an idle stream sends a numbered heartbeat. A gap, missed heartbeat, new stream or reconnect starts a fresh follow with current demand.
* Snapshots and pushes include the engine epoch and the contiguous prefix of submissions the realm has decided. Overlay only later predictions. A reply resolves a waiting caller. Coverage removes a prediction. Either can arrive first, and a lost reply can be recovered by sending the same submission again.

After a loss, several steps can arrive as one `Changed(old, new)`, and a value that returned to its old value shows no change. Live handlers already accept this. The realm preserves each journal occurrence for stored handlers and tracks current inputs for maintained rules ([stored-data.md](stored-data.md#offline-changes)).

## NATS JetStream

The session row below describes the shipped lease. The held state also carries the [activation and claim](#routing) that delivery checks: `held { holder; connected; activation; claim }`.

Short lived data lives on NATS JetStream. This needs NATS 2.11 or newer with JetStream, for per message TTL and per key TTL with expiry markers. The realm creates these resources at startup. A bucket holds one realm only, so realms stay apart by construction and an owner's optional NATS leaf can hold its realm's bucket. All bucket access goes through one function, because the bucket's JetStream domain will differ on a leaf. Engines get read and write rights through a bucket declaration in `transport-routes.yaml`; the realm coordinator alone may create it, and engines retry until it exists.

| Resource | Content | Behaviour |
| --- | --- | --- |
| `sessions_<realm id>` KV bucket, one per realm | one key per session, `<protagonist kind>.<protagonist id>.<session id>`, value `SessionEntry { protagonist; since: Instant; state: held { holder: EngineId; connected: Instant } or vacant { last: EngineId } }` | each session is a lease ([Leases](#leases)): while the protagonist is connected, the holding engine rewrites the key every 20 seconds with a 60 second TTL, so an engine that loses NATS for a while ends nothing; on a quit it writes the session vacant with a TTL equal to its engine kind's vacancy and stops. A vacant session is alive, so a server move or a rejoin takes it over, but nobody holds it (decided 2026-11-25); it names the engine that left it (decided 2026-12-04). `connected` is when the holder's connection began, on the holder's clock, and the later connection holds the session (decided 2026-11-24): a server move works in either join and quit order, and a late write of an engine the protagonist already left never displaces the engine it moved to. `since` is when the session began (decided 2026-11-26): a new session begins at its connection instant, the instant its claim carries, however late its engine sees the join; a session whose key expired while the protagonist stayed connected begins again when its engine writes it back, since the old session ended with the key; a rejoin while the session is vacant and a server move keep it. An expired key ends the session, so a crashed engine's sessions end on their own within 60 seconds, and a protagonist who reconnects in that time recovers the session. The realm keeps no vacancy timers; after connecting to NATS it waits 60 seconds before treating a missing key as ended, so engines can write their keys back after an outage |
| `observations_<realm id>` KV bucket, one per realm | what each engine can produce, what readers want and the answers ([Demand across engines](#demand-across-engines)) | the producer row is rewritten every 3 seconds with a 10 second TTL, the other rows every 2 minutes with a 5 minute TTL; watched by engines, so they survive realm restarts and outages |

Not on streams: stored data and `Due` (transactions, exactly once, realm owned) and mirrors no reader on another engine demands.

### Leases

A lease is one key of a KV bucket that one holder keeps alive (decided 2026-11-24). Sessions are the first leases; the rows of the observations bucket are leases too. One primitive, `Leases<H : Comparable<H>, V>` in the messaging platform, generic over the holder id `H`, keeps every guarantee for all of them:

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
| Live effects in flight | A completed effect stays completed. Never replay it at the next holder. What a rule was still going to start is dropped. An uncertain attempt reports `Unknown`. Overrides are worked out again on the new connection. |
| Mirrors | `Removed` then `Added` with `because = Tracking`; tracking restarts on the new engine |
| Stored derives over mirrors | keep their last result |
| Overrides | worked out again on the new engine, from the same formulas |
| `Runtime` objects | closed with their creator, re-created with it |
| Running steps | follow the step entry's `onRejoin` ([interactions.md](interactions.md)) |

While a protagonist is away, live handlers simply do not apply because their parameters cannot be resolved.

## Checks

All checks form one list. Errors block publication; warnings and info never block. Findings show on the causing field or entry, with quick fixes where possible. Extensions add checks through the same `RealmCheckProvider`.

**Build time (KSP)**

- unresolvable handler parameters
- key fields that are not identities. A variable of a creator also takes `Id`, text, whole numbers, worlds and choices ([stored-data.md](stored-data.md#keys)), and the realm checks those
- designed, not built: live access in wire verdicts (14), two live anchors, and command nodes whose event fields do not match the path arguments (5)
- incomplete capability implementations
- Kotlin exhaustiveness

**Realm while editing** (existing `RealmCheckProvider`, computed through the query graph). Built and not merged: the rows about a value that only some ways bring and about inputs. Not built: the rows about migrations, tied priorities, live handlers on `Changed<T>`, stored derives that read mirrors, and all `info` rows.

| Level | Finding |
| --- | --- |
| error | formula type errors (unhandled union kinds, non exhaustive `when`) |
| error | formulas needing engine or stored data in realm run fields |
| error | keys not fillable from scope by name and type |
| error | a value of a chain that only some ways bring, fixed by an input where they come together |
| error | an input that needs a value and that a link leaves open |
| error | an input named like a variable, another input or something the entry itself gives |
| error | `dynamic()` cycles |
| error | derive cycles |
| error | unfinished migration inputs |
| error | failing migration dry runs |
| warning or error | a key such as a world or an item that a server running the book does not have: an error when that server reported and lacks it, a warning when it never reported, cannot tell, or the key is of an open kind |
| warning | tied allow and deny priorities |
| warning | tied priorities of two overrides on the same variable or thing of the game |
| warning | live handlers on `Changed<T>` when T can change offline |
| warning | stored derives reading mirrors |
| info | mirrors always tracked because of a handler |
| info | `All<T>` of a mirror that changes often, since it publishes every key across engines |
| info | formulas reading polled values |
