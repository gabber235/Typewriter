# Events and handlers

How something that happens (a click, a chat message, a tick, a fired link) reaches code, how that code decides or reacts, and how chains of entries follow from it.

The seven primitives are summarized in [overview.md](overview.md). Stored values, keys, and transactions are in [stored-data.md](stored-data.md); mirrors, demand for mirrors, sessions, and routing between engines are in [live-data.md](live-data.md); steps and interactions are in [interactions.md](interactions.md); overrides are in [overrides.md](overrides.md); formulas and `Var<T, C>` are in [formula-language.md](formula-language.md). Every term is listed in [glossary.md](glossary.md).

## Event

An event is a plain Kotlin type that says one thing happened. Extensions declare their own events next to the types they use (common code, or the capability that owns those types). Every event is a Typewriter type, `@TypewriterType(id = ...)` like any value type, so it crosses engines as its catalog value and an engine with the class decodes it through its binding; every field must therefore be a Typewriter type, which KSP enforces, and an event that is no Typewriter type is a build error.

- **One event type per meaning.** What a particular delivery may do (decide, change, which thread it is on) is typed on the source, not on the event.
- **Meaning decides how many events exist.** A change with a different effect at the packet than at the Paper event is two events: `ClientPosition` is a fake view on the wire, `PlayerMove` really moves the player. The same effect (`ArmSwing`) is one event: the first source starts the occurrence, the others join it. Nothing may rely on the packet arriving before the Paper event.
- **Raw input becomes intent events.** A raw key press becomes `Confirm` only when it is the key currently offered ([dialogue.md](dialogue.md#6-the-key)), so a raw key is only taken when it is the offered key. Input with one holder, like the hotbar wheel, needs no intent event: its handlers take the raw event.
- **Subject.** Most events have a subject, usually a protagonist. Events without a subject (`Tick`, world events) turn handler parameters into a query, see [Events without a subject](#events-without-a-subject).
- **Engine neutral core.** `Tick` belongs to the Basic extension, not to core. How another extension declares that it needs Basic is not designed (node 24). Core events say protagonist, never player (`ProtagonistJoined`). `Player` is only a Minecraft capability trait or part of a Minecraft event name (`PlayerMove`).

Lifecycle events are ordinary events with the same handler rules: `Added<T>`, `Removed<T>`, `Changed<T>(old, new)` fire for every stored value ([stored-data.md](stored-data.md)), mirror, and watched formula ([live-data.md](live-data.md)). `Due` is in [stored-data.md](stored-data.md).

### Emitting

Events without a source are emitted by handlers. `emit()` queues: the emitted event is decided after the current event finishes. There is no nesting.

An event with a subject runs on every engine that holds that subject, here and through [delivery](live-data.md#routing) elsewhere. Events without a subject stay local. Engines that subscribe to a source of another engine observe what it allowed. A source decides inline on its own engine. No network request can delay or amend that verdict.

```kotlin
@Rule
suspend fun PlayerChat.detectGreeting() {
    if (message.startsWith("hello")) emit(Greeted(protagonist))
}
```

A handler that emits a narrower event is a filter. Together with subscribed events this covers filtering without a separate filter concept.

### Order

There is no order among handlers reacting to the same event (stable in practice, not promised). Order between events comes from the queue. Across engines, order is per identity in commit order ([live-data.md](live-data.md)).

## Source

A source turns something outside Typewriter (a Paper event, a packet, a timer) into events. Sources are lazy: a source only produces what some handler could actually run for. That is the same notion of demand used for mirrors ([live-data.md](live-data.md)).

### Writing a source

A source is a class implementing an engine neutral interface; the engine it runs on supplies a helper for its own event system (decided 2026-11-03). No generator knows Paper.

One keyed source serves every event (decided 2026-12-04): its demand is the set of keys some handler could run for, and a key follows the event's key shape, the subject and the subscription (`EventKey(subject, subscription)`); other identity fields join the key once a parameter can narrow them, like a mirror's `@Key` fields. A plain event is the case whose subscription is `Unit`, so its keys are the subjects a handler could run for; a subscribed event such as `Tick<S>` has one key per subscription and no subject. A published entry is known by its id and use, so an edited one keeps its key and the source is told again what the entry is now. A publication that leaves the entry as it was tells the source nothing. The engine opens a source before its first wanted key, tells the returned `Serving` each net change of its keys and of what they subscribe to, one after the other in graph order (a publication is an input of the graph too, so an edit never overtakes a key that opens or closes), and closes it after the last key's grace. The same key is the row of the cross engine demand bucket ([live-data.md](live-data.md#demand-across-engines)).

```kotlin
interface Source<E : Event, S : Any> : EnginePart {
    val event: KClass<E>
    val subscription: KClass<S>      // Unit for a plain event
    fun open(sink: Sink<E>): Serving<S>
}

interface Serving<S : Any> : AutoCloseable {
    // [toServe] has what each of these keys serves from now on: a new key, or one it serves already whose entry changed.
    fun changed(toServe: Map<EventKey, S>, closed: Set<EventKey>)
}

// [subscription] is the object itself, or the id and use of a published entry, which `resource` then gives.
data class EventKey(val subject: Identity?, val subscription: Any)

interface Sink<E : Event> {
    fun decide(event: E, origin: Origin?, apply: (Outcome<E>) -> Unit = {})
}
```

The Paper engine's `PaperEvents` turns most Paper events into a source with only the conversion left to write:

```kotlin
class BlockBreakSource(paper: PaperEvents, stacks: PaperStacks) : Source<BlockBreak, Unit> by
    paper.source(BlockBreakEvent::class, BlockBreak::class, { player }, causedBy = { player }) {
        BlockBreak(player.protagonist, block.blockData.typed, block.place, stacks.heldBy(player))
    }
```

- `source` listens, decides, and cancels the Paper event on deny. It skips an event Paper already cancelled, unless `ignoreCancelled = false` leaves that to the conversion, as clicks need because Paper calls every click in the air cancelled. The conversion returns `null` when the event does not apply. A deny on an event Paper cannot cancel logs a warning once, unless the source says with `deny = { ... }` how that event is refused, as `ChangeWorld` does for a respawn.
- `origin` says who actively caused the event. When that is the event's player, their protagonist gives the session, since a Minecraft session id is the UUID. A source says it with `causedBy`, and leaves that out when nobody caused the event, also when a player only undergoes it (decided 2026-12-28, built and not merged; in V1 `PaperEvents.source` always fills in the player).
- A `change` verdict is applied with `apply = { damage = it.event.damage }`, read from `outcome.event`.
- `PaperEvents.listen` is the fallback for unusual cases, such as a cause that is not the subject.
- `PaperEvents.own(player) { ... }` (designed for the camera in node 18b, not built) marks a game change as Typewriter's own: a Paper event raised inside the block, for that player, reaches the conversion with `own` true, and a source returns `null` for it. Other plugins still see the Paper event. The block is not suspending, so the mark covers exactly the call that raises the event. The same rule as `wire.send` for packets ([packets.md](packets.md#5-typewriters-own-packets-get-through)); first use is the camera's body follow ([scenes.md](scenes.md#5-typewriters-own-moves)).

| Detail | Who does it |
| --- | --- |
| Opening before the first wanted key, telling each net change of keys and of the entries behind them, closing after the last key's grace, recomputed on publish | event runtime |
| Occurrence id, running verdicts inline, merging the outcome | `Sink` |
| Applying the outcome | the `apply` block; follow ups and after handlers run once it ends |
| After the local verdict, send allowed portable observations once to each [subscribed engine](live-data.md#demand-across-engines), even when it holds no session for the subject | source runtime |

A verdict handler that throws counts as `pass` and is logged. Packet sources and their dedupe arrive with the [packet layer](packets.md) (14). A test can use a small test source with a real `Sink`, without Paper.

### Engine parts

`EnginePart` is a marker for a class an engine builds and runs (decided 2026-11-03). Implementing it is the registration: there is no list to write and no annotation to forget.

1. KSP finds every concrete class or object implementing `EnginePart`, generates a provider, and adds a row to the provider index (`enginePart`). This is the first processor searching by supertype instead of annotation. The provider asks for each constructor parameter by its class, or hands out the object itself; a part that is not visible, has more or less than one public constructor, or takes a parameter with no class of its own (a type parameter) is a build error.
2. On start, the engine reads the index for the source parts it loaded, so a Paper part only reaches Paper, and adds each class to its deployment Koin ([engines.md](engines.md#wiring-inside-an-engine)).
3. The generated provider builds each class from its constructor, asking the deployment for each parameter by its class, so an extension reaches `PaperEvents` by asking for it and never depends on Koin; the deployment turns each provider row into one Koin single (decided 2026-11-22).
4. The event runtime asks for every `Source` and opens them by demand. The Koin closes with the deployment.

A missing constructor dependency fails at engine start, naming the class and the type, because KSP cannot see what Koin provides. `Source` extends `EnginePart` and others may follow. `RuntimeRegistrar` stays for imperative setup.

### Occurrences and dedupe

One occurrence can reach several sources (packet and Paper event can both decide and change). Sources may overlap; the meaning rule above says whether the second one joins the occurrence or is a separate event.

The occurrence dedupe key is (connection, kind, client sequence number) when the packet has one, otherwise per connection order. Never timing or same tick guesses.

### Subscribed events

An event type may take a subscription type parameter: `Tick<S : TickSubscription>`. The source only emits for the subscriptions in its keys and passes the subscription to the handler as `subscription`.

```kotlin
@TypewriterType(id = "...")
data object EveryTick : TickSubscription

@Rule
fun Tick<EveryTick>.animate(animating: Animating, chat: HasChat, history: ChatHistory) = ...
```

A subscription is either a Kotlin object that is a Typewriter type (code; the event carries its subscription, so it is a catalog value like the event), an entry type (content: one subscription per published entry), or a list item type inside an entry (content: one subscription per published item).

How it works:

1. KSP indexes every (event, subscription type) pair used by a handler: the plan's `subscription` is `HandlerSubscription.Object(EveryTick)` or `HandlerSubscription.Entries(IntervalEventEntry::class)`. Any other subscription type (a plain class, an object that is no Typewriter type, a type parameter) is rejected at build time. Item types inside an entry are not built yet.
2. Publication turns each pair into subscription instances: one for an object, one per published entry or item for a content type. These stay live across hot publish: an edited entry is the same subscription.
3. The source receives only the keys that currently have a runnable handler, through `Serving.changed(toServe, closed)` on the `Source<E, S>` it is, and indexes them its own way (a timing wheel, a map by region). The engine closes it once its last key's grace passed.
4. An occurrence for an entry says which one it is for with `resource`, the one of its key, since two uses of one book can have equal entries. An event that leaves it out fails where it is raised. Handlers get the entry as it is published when they run. One that was deleted by then is found by no handler that asks for it, as a `Candidate` or as its subscription. A handler that asks for neither still runs, until the key closes after its grace.
5. An occurrence reaches only the handlers of its subscription. A `Candidate<C>` of the subscription's own entry type is that entry only (`Param.Candidate.ofSubscription`), with its book condition.

The basic extension's `Tick<S : TickSubscription>` is the first subscribed event. A subscription names its `interval`; `EveryTick` is 1, and `IntervalEventEntry` is an entry subscription that starts its links for every held player its book applies to. The Paper tick source counts each key's interval from the tick its key opened (`TickSchedule`), not from `tickNumber % interval`: it is first due one whole interval later, then every interval, so intervals that open at different ticks spread their load, and an entry that is edited keeps its phase as long as its interval stays the same.

Subscriptions a source cannot index are not subscribed events. Use `Candidate<E>` plus an `if` in the handler instead; entries stay pure data.

Appearing and disappearing state (being in a region, being near an NPC) is not an event. It is `Added` and `Removed` of a `Live` value; see [live-data.md](live-data.md).

## Demand

A source's demand is the set of its keys that currently have a handler whose other parameters are satisfiable. Demand is computed from handler parameters, so a source never runs work no handler could use. Demand for mirrors (`Demanded<T>`) follows the same rule and is described in [live-data.md](live-data.md).

## Handler

A handler is a Kotlin function with the event as receiver and typed parameters. Its parameter types decide when and where it runs; its return type decides its phase and what it produces.

```kotlin
@Rule
fun NpcClicked.talk(running: Running<SpokenDialogueEntry>, mood: Mood) = ...
```

This runs when an NPC is clicked, only if the clicking protagonist is in a spoken dialogue step and a `Mood` exists for the clicked NPC.

### Parameters

Parameters take plain types. A type as a parameter is the requirement; nullable means optional. There are no wrapper types such as `Present<P>` or `Held<H>`. An entry value is never a parameter: it is read in the body through an accessor ([Reading entry values](#reading-entry-values), decided 2026-11-23), and a parameter named like a field of the entries the handler reads is a build error that names the accessor to use.

```kotlin
fun Tick<EveryTick>.animate(
    animating: Animating,
    chat: HasChat,
    preview: Simulating?,
)
```

Core resolution is a small fixed set. An extension adds value types, and a `RuleProvider` for a value that comes from outside. Not built: `List<T>`, `All<T>`, and a `Runtime` type.

| Parameter | Resolves to |
| --- | --- |
| A `Stored`, `Live`, or `Runtime` type | The value at keys filled from the subject or event fields; free keys iterate (one run per value). |
| An identity (`Protagonist`, `Step`, `Npc`, ...) | The subject, or the event's only field of that kind. |
| A live capability trait (`HasChat`, `HasInventory`, `HasHealth`) | The engine object for that identity. |
| `List<T>` | One run with the values that exist at these keys, filled like `T` from a list field or by `@From`; missing keys drop out. |
| `All<T>` | Every value of type `T`; for a mirror, on every engine ([live-data.md](live-data.md#demand-across-engines)). |
| `Candidate<E>` | One run per published entry of type `E` whose book applies to the subject ([book-composition.md](book-composition.md#conditions)). Each type argument of `E` is `*` or the handler's event (`Candidate<CancelableEventEntry<E>>` finds only entries about the occurring event); any other argument is a build error, since the plan names the entry by its class. |
| `Outcome` | The final outcome; lets an after handler also see denied events. A verdict handler decides the outcome, so taking it there is a build error. |
| `Origin` | Who actively caused this occurrence: the session and its `PrincipalId`. Its source leaves it out when nobody did, such as for a `Tick` or for something a player undergoes (decided 2026-12-28, built and not merged). Without one the handler is skipped; `Origin?` makes it optional. It also decides whether [equal starts](#tick-pipeline) count once. |

Live capability traits are provided by the engine (`PaperProtagonist : HasChat, CanMove, CanBurn, ...`). Optional capabilities are plain Kotlin type checks. Every other class or interface is an ordinary value that a `RuleProvider` of the engine gives, such as `PaperPlayerState`. The build accepts it, and a handler whose value nothing provides does not run on that engine.

### What KSP generates

KSP generates a thin `EnginePart` per handler whose parameters are described as data; resolution is ordinary code in the runtime (decided 2026-11-03). The example is an extension's own entry with a `locked` field: `fun BlockBreak.vault(entry: Candidate<VaultEntry>): Verdict`.

```kotlin
// generated
class BlockBreak_vaultHandler : VerdictHandler<BlockBreak>, EnginePart {
    override val event = BlockBreak::class
    override val params = listOf(Param.Candidate(typeOf<VaultEntry>(), name = "entry"))
    override val onTimeout = Timeout.Pass

    override suspend fun run(event: BlockBreak, values: List<Any?>): Verdict =
        event.vault(values[0] as Candidate<VaultEntry>)
}
```

The plan is the one source for resolution, demand, and placement, and later for debug output. Later layers add a `Param` kind and its resolver. The kinds today are `Identity`, `Value` (a trait, a stored or a live value), `Candidate`, `Triggered`, `Subscription`, `Origin`, and `Outcome`.

KSP discovers a top level `@Rule` by its receiver and function name. Overloads with the same plan name are an error. An event or triggered step supplies an occurrence. A verdict decides the occurrence and a Unit result runs after it. A maintained rule on `Values<R>` or a stored record produces an answer for eligible keys. The owner of that answer determines how long to maintain it. Matching an occurrence never depends on the lifetime of a result it might produce.

Providers expose external information. A changing provider publishes an immediately readable state with a token for the current snapshot. Pending means the source cannot answer. A ready snapshot can establish absence. The binding plan shares role assignments and reads one consistent set of provider answers. A computed rule can supply an ordinary input on demand when its receiver and arguments are available. A retained result needs a discovered policy and a host that owns its lifetime.

While resolving prerequisites the engine keeps earlier answers observed. If a gate closes during a cold read, the engine cancels the obsolete resolution. It checks the graph answers and provider tokens together before invoking an action. Once the action starts, a later cold read suspends it in place.

KSP also generates an `EventShape` engine part for every concrete event class or object: the event's subject (its only identity field, or none), the kind of that subject, and every identity field. The runtime reads subjects through it without reflection. An event may have two fields of one kind, such as a `killer` and a `victim`. `@EventSubject` picks the one it is about, when there is one. Without it the event has no subject, and each link says for whom it goes on ([`protagonist`](#protagonist-is-an-ordinary-value)). A handler parameter takes the field with its own name, and any other name is a build error. In V1 the links of an event without a subject still go nowhere; the chain pull requests change that.

Live objects come from the engine, which is what keeps handlers engine neutral:

```kotlin
interface RuleProvider : EnginePart {
    val id: String
    val inputs: List<RuleInput>      // such as protagonist: Protagonist
    val result: KType                // such as PaperProtagonist
    val effectful: Boolean           // whether it can act on the game, so a pure rule may not ask for it
    val sampled: Boolean             // the game as it is now, which a live writer may take
    fun peek(values: List<Any?>): RuleAnswer<Any?>   // answers at once; a live writer needs it, and by default it is pending
    suspend fun resolve(values: List<Any?>): Any?
}
```

The runtime checks the result against the requested trait; `null` or the wrong type means the handler does not apply.

### Reading entry values

A rule reads published fields through `Values<R>`, a `RecordScope<R>` at the resource root. Selecting a nested record selects its address. Calling a generated leaf reads that field with the subject and chain context. A cold read can suspend at the call. An after effect that ran before the read is never replayed.

```kotlin
@Rule
suspend fun Triggered<SimpleMessageActionEntry>.send(chat: HasChat) {
    chat.send(message())
    complete()
}
```

On `Triggered<E>` and `Running<E>` the receiver is the scope, so accessors read bare (`message()`, `spoken.minLines()`). On a `Candidate<E>` parameter they are reached on the candidate (`entry.condition()`). Nested records read the same way at any depth, with no segment limit. A record field gives the record's own scope one level deeper (an optional record gives `RecordScope<R>?`, and whether one is stored is its own read). Lists, sets and maps of records give `List<RecordScope<R>>`, `Set<RecordScope<R>>` and `Map<K, RecordScope<V>>` in stored order, so `options[i].text()` reads the `text` field of the i-th option record, and a list or map of `Var`s reads each item as its value; an accessor composes the reader's primitives (a value, its presence, its items, a record's scope) by the field's shape, to any depth; inside the engine a path addresses an item by its stable item id, not its index. There is no whole value read: a helper that needs a record is written on its scope (`fun RecordScope<Spoken>.wrapLines(text: RichText)`). A derive on an entry that is not a running step takes `Values<ThatEntry>` as its receiver. One rule covers every generated scope: a record field named like a member of a scope KSP generates for it is a build error, since the member would hide its accessor. The members are read from the scope declarations: `recordRoot` and `recordPath` on every record's `RecordScope`, `role`, `subject` and `context` on every record's presentation scope (a `Layout`), and `entry`, `resource`, `subject`, `context`, `reader`, `priority` and `event` on an entry.

- **The entry reader.** Every accessor resolves through one reader (`ResourceReader`: `read`, `has` and `items` at a path from the entry's root). A stored value, a `Var` (value or formula) and a nested record field all resolve through it; where a value is stored is the reader's own concern. The engine's reader reads through the value queries the engine and the realm share (decided 2026-12-04, [formula-language.md](formula-language.md#interpreter)). An entry scope carries its entry's resource identity, since a decoded entry has no id and a scope that outlives its publication reads the one applied now. Check in the plan that KSP can generate accessors for entries from another extension.
- **Accessors only.** The accessors are the only path to entry values, and derives stay pure. A lambda that runs later (a callback) runs as a handler with its own scope.

A formula that fails counts as a failed handler and is logged; for a verdict that means `pass`.

### Resolution

- **From the subject, else from the only field of that kind.** A value whose key is a `Step` resolves from the event's only `Step` field, so events can address a step:

  ```kotlin
  fun Confirm.advance(running: Running<SpokenDialogueEntry>)
  ```

- **Every key must resolve.** A stored value is keyed by `@Key` fields ([stored-data.md](stored-data.md)); each key fills from the subject or event fields. Set keys (`Friendship(@Key pair: Set<Protagonist>, level)`) fill from all event fields of that kind.
- **Two fields of one kind.** When an event has two fields of one kind, such as `killer` and `victim`, a handler picks one by the name of its parameter: `killer: Protagonist`. Any other name is a build error. The annotations `@As` and `@From` are a design for derives and are not built. A derive's receiver entry marks its fields the same way (`@As(Parent::class) val parents`).
- **Same kind means same identity.** Parameters of the same identity kind refer to the same identity, one parameter per trait, ECS style:

  ```kotlin
  fun SwapHands.heal(health: HasHealth, inventory: HasInventory)
  ```

- **Unresolved means not applicable.** If any parameter cannot be resolved, the handler does not run. Zero values skip it; many values run it once per value. While a protagonist is away, its live handlers simply do not apply. The exception is `Elapsed<D>`, whose row would be lost: a missing input [refuses it](stored-data.md#due).
- **Unresolvable at build time is an error.** KSP rejects a handler whose parameters can never resolve (for example a protagonist trait on an event without a protagonist).

Variants (Java chat versus a Bedrock form) are chosen by the step when it starts, by adding a different stored value. There is no "most specific handler wins" rule.

### Events without a subject

For `Tick` and world events, parameters become a query and the handler runs once per match. `fun Tick<EveryTick>.animate(animating: Animating)` runs once per `Animating` value. Stored types are indexed per type, so a query costs about the values it finds.

### Where a handler runs

Parameter types decide placement. The realm sees this statically, and the panel catalog can filter on required capabilities.

| Handler asks for | Runs |
| --- | --- |
| Only stored data | Once, on an engine where the event happened; for realm delivered events (`Changed<T>`, `Due`), on the realm ([stored-data.md](stored-data.md#offline-changes)). |
| Mirrors, no live trait | On the engine that owns the mirror, without live object access. |
| A live trait | On the engine where its subject is live. The handler runs on a worker; the engine's trait implementation places each read and effect ([tick pipeline](#tick-pipeline)). |

A handler needs exactly one live anchor. When it would need two, it reads the second through its mirror:

```kotlin
fun Trade.check(seller: PaperProtagonist, buyerHealth: Health)
```

Routing an event to that engine is described in [live-data.md](live-data.md); offline behavior in [stored-data.md](stored-data.md).

### Return value decides the phase

| Return type | Phase | Notes |
| --- | --- | --- |
| `Verdict` | Decision | Pure. A cold read shares the occurrence deadline. |
| `Unit` | After | Runs after the outcome was applied (the source decides when). May suspend. |
| `Live` type | After | Writes a mirror on the owner thread at tick end ([live-data.md](live-data.md#writers)). Never suspends. |
| `Runtime` type | After | Creates the runtime object; returning another replaces the previous one of that type, and a different value counts as a change. |

Non cancellable events (`Tick`) accept only after handlers.

```kotlin
@Rule
fun EntityDamage.health(player: PaperPlayerState): Health = ...
```

After phase writers see the post event value; verdict handlers reading the same mirror see the pre event value.

### Verdicts

A verdict is `allow`, `deny`, `change`, or `pass`. Pass means "not my business" and never overrides a lower priority decision.

Resolution:

1. Pass verdicts drop out.
2. Changes apply from low to high priority. Each change is a pure function; a higher one sees the lower one's result.
3. Allow versus deny is won by the highest priority. A tie means deny wins at runtime. A warning in the realm for such a tie is designed and not built.
4. A foreign deny is never undone.

Priority: a `Candidate<E>` verdict carries the priority that entry gets from its [configuration](configurations.md). A handler with a stored value from a step uses the step entry's priority. Pure extension handlers get a low default.

### Follow ups and cancel

Every verdict may carry a follow up: `allow { }`, `deny { }`, `pass { }`. A follow up runs when the final outcome matches its verdict: a deny follow up on denied, allow and pass follow ups on allowed. `pass(on = Allowed | Denied | Any) { }` chooses when a pass follow up runs (default `Allowed`; `Any` receives the `Outcome`). One handler can thus hold the decision and every reaction.

The outcome is Typewriter's own, from its verdicts. Another plugin cancelling the Paper event after that does not change it (decided 2026-11-04): this is often what a server wants, such as a fake mine where another plugin cancels the break and resets the block while Typewriter still rewards it. An event already cancelled before Typewriter's listener is skipped through `ignoreCancelled`, like legacy.

Rule control (cancelling world behavior) is a cancelable event entry, like legacy. There is no separate rule entry concept. The shared entry does this for every cancelable event ([Event entries](#event-entries)):

```kotlin
@Rule
suspend fun <E : CancelableEvent> E.rule(
    entry: Candidate<CancelableEventEntry<E>>,
): Verdict = when {
    !entry.condition() -> pass()
    entry.cancel() -> deny(reason) { entry.fire(produced()) }
    else -> pass { entry.fire(produced()) }
}
```

The triggers fire exactly once either way. Deny and start goes through a deny follow up, so it only starts if that deny wins. When two cancelling entries both deny, both fire their triggers, like legacy; clash rules settle competing starts ([interactions.md](interactions.md)).

By default an after handler only sees allowed events. A handler that asks for an `Outcome` parameter also sees denied ones.

The gateway reports one outcome per intended destination. `Done` means a matching handler finished successfully for this occurrence. Starting a longer operation reports its identity and subsequent progress separately. `Denied(reason)` is an explicit refusal. `Failed(reason)` describes a known execution or validation failure, including a wrong type or publication. `NotHandled` means no eligible destination or handler. `Unknown` means the effect may have happened. Do not equate any failure with rolling back effects.

Keep local verdict merging inside one decision. Across recipients return the individual outcomes, including partial success. An observation can lead to further events, but never changes the original verdict. See [routing](live-data.md#routing).

Events have no sender field. Who caused an occurrence travels beside the event as its origin, filled by the source and never by the event: the panel engine fills it from the tab's session, Paper from the player who actively caused it. It is left out when nobody did (decided 2026-12-28, built and not merged). A client cannot fake it, because the gateway verifies the broker-bound user against the session only engines can deliver to engine inboxes, and only the host of the panel engine can deliver what a user asked for. A handler that needs it asks for `Origin` and passes it on explicitly; nothing reads it implicitly.

```kotlin
@TypewriterType(id = "...")
data class UseLocation(val protagonist: Protagonist, val into: BoundPath<Location>) : Event   // `player` in V1

@Rule
suspend fun UseLocation.giveLocation(player: PaperSample) =
    when (val found = player.of(NO_PLACE) { position.location }) {   // NO_PLACE is an EventReason of the extension
        is Sampled.Found -> into.fill(found.value)
        is Sampled.Missing -> into.unavailable(found.reason)
    }
```

`protagonist` is the subject, so the field the location goes to cannot change where the event is sent. The rule gives the value and saves nothing. The realm saves it as an edit of the user who asked ([capture.md](capture.md)).

Keep `emit(event)` asynchronous. For an explicit action that needs feedback, `send(event)` waits for the addressed outcomes. The runtime binds the origin from the verified context. Resolve destinations once and retry only within the original activation. A timeout does not cancel a running handler.

### Threads

There is no "main thread". Live access runs on the thread that owns the identity (protagonist, entity, region), so Folia style region threads work.

- **Packets are never held.** Verdicts on wire events read only network safe data: stored values, formulas, and `Live` mirrors (last committed value; at most one tick old for a writer, and a derived value can be older while a recheck runs). Live traits are forbidden there.
- **Live access on world events only**, on the owning thread.
- **Other threads** read the last committed mirror value without a hop.
- **Codegen rejects violations** at build time.

Paper waits for a decision within one monotonic deadline for the occurrence and the remaining budget for the tick. A warm read returns inline. The Paper thread never runs a creator's criterion or book condition, nor waits for a worker without this limit: when such an answer is not current, a worker works it out and the decision waits within the budget. A join waits the same way for the book conditions of the new player, and a slower one opens the sources of that book later. A timeout counts as a pass unless the rule specifies `@Rule(onTimeout = Timeout.Deny)`. Other decisions still count. Late answers can warm future reads but cannot decide the past occurrence or start its follow ups.

### Tick pipeline

Chosen 2026-11-03, after a prototype compared it with waiting per write, chain transactions, and starting each chain at once. Priorities: few context switches, little work on owner threads, and Typewriter out of the way. The prototype simulated the game thread and the realm distance, so the plan checks these numbers on real Paper.

1. **In the event, on the owner thread.** The verdict decides at once. Each chain start joins a queue, without waking a thread. Equal starts in one tick, with the same subject, entry and context, count once only when they come straight from the links of an event that the same player actively caused, so an autoclicker does not run a chain three times. A player who is only involved is not enough. The `Origin` that the source gives the event tells which it is. Everything else always runs: variable changes, deadlines, calendar moments, ticks, events without a player, and events a player undergoes. The rule is about that one step and never about the chain: what comes behind it is caused by the chain and not by the player, so when the entry that counted once leads to eight equal starts, all eight run. The same holds for an event that a rule raises (decided 2026-12-28, built and not merged).
2. **At tick end, on the owner thread.** Mirror writers run for demanded keys (decided 2026-11-04). This is the live copy, so it includes the event's own result, and it is the only handler code on an owner thread. One worker wakes for the whole engine.
3. **On the worker.** One worker rechecks the formula graph once for everything that changed (decided 2026-11-04, [live-data.md](live-data.md#formula-changes)). The tick's chains do not wait for it. A chain reads samples at least as new as its own tick's, also while the worker is still busy with an earlier tick. Only a chain that needs something not worked out for those samples yet, such as who is in an audience, suspends until it is, and holds no worker meanwhile. A handler of a change the recheck finds starts at once instead of at the next tick end. Workers take chains until the queue is empty and run each chain's handlers in one go. A worker stuck in a slow handler holds up only that chain: the next tick's worker takes the rest.
4. **Effects.** Apart from writers in step 2, handlers never run on an owner thread. An engine's trait implementation chooses where each effect runs, not the shared trait, because this differs between engines. Paper sends chat from the worker and queues a world change for the owner thread; all queued changes of a tick share one visit. An effect sent after a queued change joins that queue, so effects keep their order.

Every chain gets the same limit: at most one owner visit to read live values, one owner visit per tick for world changes, a realm wait only for a `require` guard ([stored-data.md](stored-data.md#transactions)), and a wait only for a mirror read that misses on another engine ([live-data.md](live-data.md#demand-across-engines)).

Accepted costs: a chain starts up to one tick after its event, while the verdict stays instant. A player who leaves right after paying can lose the item, as in every option tested; what must arrive is stored as owed.

Open for the plan: the real names and shapes of the worker and the effect queue (the design so far only sketched them, and they must not become magic types); and how a handler's live reads reach step 2: KSP knows its parameters, and `FormulaReads` knows its fields at publish, so writers can run before the chain ([formula-language.md](formula-language.md#what-a-formula-reads)).

Built so far: `Chains` parks every chain start until Paper's `ServerTickEndEvent` (`TickEnds`), merges equal starts with equal context (built and not merged: only those straight from an event the player causes, see step 1), and runs each chain in its own coroutine on at most four workers of the engine's dispatcher; a chain that starts a chain parks it for the next tick end, so a trigger loop runs one hop per tick. Mirror writers run before that tick's chains start and `Rechecks` is the one recheck worker. The effect queue is not built.

Folia (decided 2026-11-03): the first version targets Paper's server wide tick end. Picking up queued chain starts stays one small piece of the Paper engine, so the design does not block Folia. Folia later replaces only that piece, with a next tick task per active player, because no per region tick end hook was found. Expected cost there, not measured: one post per active player per tick, and chains start up to one tick later.

### In flight work

Typewriter counts its own work so a host can drain it before it closes runtimes or activates a rollout:

- The engine counts by construction, not per call site (decided 2026-11-24): its one dispatcher counts every task from its dispatch until it ran, and its host counts every outbound operation until the result is back with its caller. Each item names its subjects from the coroutine context (`WorkSubjects`), so a drain that runs out names whose work stalled. The loader counts its own work the same way, as the host's work of no runtime (decided 2026-11-27): its tasks, its file operations and its own messaging.
- The realm side counts pending transactions the same way ([stored-data.md](stored-data.md#who-waits-for-a-commit)). A future `Due` is not in flight.
- The count is the host's `InFlightWork`. The artifact host exports it as the gauge `typewriter.work.in_flight` and drains it, for at most its configured bound: all of it before it closes its runtimes, and only the leaving runtimes' items before a rollout activates a candidate, since every item names the runtime that began it. Either drain logs the work still in flight when the bound runs out.

Game verification no longer reads this count: since 2026-12-12 its checks wait in normal time until the player sees the outcome ([game-verification/README.md](game-verification/README.md)).

### Suspending handlers

After handlers may suspend. A suspended handler is cancelled when any value it resolved through a parameter is removed (step ended, stored value removed, member gone, a mirror `Removed` including `because = Tracking`). `Changed` never cancels it. Stale writes are also dropped by the owner generation check: an event for a finished step is dropped ([interactions.md](interactions.md)).

## Chain

A chain is how entries lead to entries. An entry asks for what it needs, and each link into it fills that in. The core follows the links; nothing else does.

Accepted 2026-12-27. Conditions, link records, inputs, values on a link and chains without a protagonist are built and not merged. In V1 a link is still a plain reference. The state is in [build-graph.md](build-graph.md), and what is not built is under [Chain: not proven](#chain-not-proven).

### Starts and what can be linked to

| Kind | Examples | Can a link lead to it? | What it knows |
| --- | --- | --- | --- |
| **Start** | Event, cancelable event, interval, formula event, variable event, deadline event, calendar event, and an audience with `onEnter` and `onExit` | No | Its own fields, and nothing else |
| **Triggerable** | Every action, a step, the random gate | Yes | Its inputs, and what the entries before it gave |

```kotlin
/** An entry a link may lead to. */
interface Triggerable : SequenceEntry {
    val inputs: List<Parameter>                     // what the creator adds, such as amount: Int
    val condition: Var<Boolean, InteractionContext>
}

interface Refusable : SequenceEntry { val refused: List<Link> }
interface Linking : Refusable { val triggers: List<Link> }
interface Changing : Refusable { val changes: Var<Changes, InteractionContext> }

/** The normal action: all of them together. */
interface ActionEntry : Triggerable, Linking, Changing

data class Link(
    val to: Ref<SequenceTriggers.Entry, Triggerable>,
    val condition: Var<Boolean, InteractionContext>,
    val values: List<FilledInput>,                  // at most one per input of `to`, `protagonist` included
)

/** An input of an entry or a key of a variable. What is stored remembers it by the id of its list item, so a rename changes nothing else. */
data class Parameter(val name: String, val type: Type)

abstract class FilledInput { abstract val input: String }   // the id of the input it is for
data class InputValue<T>(override val input: String, val value: Var<T, InteractionContext>) : FilledInput()
```

- A link is told apart by its place in the list, never by where it leads. So one entry can link to another twice, once with `protagonist = killer` and once with `protagonist = victim`.
- `RandomGateEntry` is `Triggerable` and `Changing`. Its ways are `WeightedLink(link, weight)`.
- An event entry is `Linking` and `Changing`, so no link fits it.
- A link leads to an entry of its own book, or of a book it [imports](book-composition.md#imports). Into a [reusable book](book-composition.md#a-reusable-book) it leads only through a use and one of its [inlets](book-composition.md#inlets-and-outlets). Whether a book has errors never depends on who links into it from outside: at the border only the inputs of an entry count, and nothing from before the border can be read behind it by name. In V1 a link can be made to an entry of any book, which is a mistake that node 13 fixes together with the imports.
- Deleting an entry removes the whole links that lead to it, and so does unlinking two entries. Clearing only where a link leads keeps the link, so another entry can be chosen. The review of a delete says first which formulas used its values (built and not merged).

### Inputs and values

1. **The type says whether an input is needed.** `Int` must be filled in on every link. `Int?` may stay empty. There is no extra switch.
2. **The value lives on the link.** It is a value or a formula, and it reads what the entry before the link knows at the moment the chain goes on, so it sees that entry's changes.
3. **The same name and type is filled in**, visibly, and can be changed. The realm does it when the link is made, not the panel, and an undo does not fill in again. This is also how `protagonist` goes along. There is no other rule for players.
4. **Nothing is "maybe there".** When only some of the ways into an entry bring a value, reading it is an error. The fix adds an input where the ways come together, and every link fills it in.
5. **A formula never changes meaning.** It remembers which entry gave the value it reads. Adding or removing an entry gives an error at most; only a fix that a creator presses points it at another entry.
6. **An entry reads the name of its input**, never the name the link used. It does not know which link was taken.
7. **A chain cannot read a value of another chain.** That needs a variable.

An input has no name of its own to win with: an input named like a variable in scope, like another input of the entry or like something the entry itself gives is refused, and an input named like a value from further back shadows it only for formulas written afterwards. The older formula keeps its value and shows as `block_break.location`.

What the panel does with it. Built and not merged, except copying a part of a chain, since the panel cannot copy entries yet.

| A creator does | What happens |
| --- | --- |
| Draws a link | Its fields open. Fields with the same name and type are filled in, the rest light up |
| Links into the middle of a chain | The new link warns about what the entries further on read and it does not bring: "`last` uses `amount` of `first`, which this link does not bring." |
| Adds an input | Every link into the entry gets a field. One table on the entry lists them, and filling down fills only the links that are still open. The names in a copied formula are looked up again on each link |
| Renames an input | All links and formulas follow |
| Drops an entry on a link, or picks one for a selected link | The condition stays on the first half, the values move to the second. A moved value that relied on that condition can show an error there, since the second half has no condition of its own |
| Deletes an entry | They first see which links go with it, and where a formula reads something of it |
| Copies a part of a chain | What it used from outside becomes an input on the first pasted entry |

### `protagonist` is an ordinary value

An entry has a protagonist only when a link fills one in, or when something before it gave one. It never appears by itself. A chain without one runs its entries as usual. An action that needs a player and gets none is skipped, with the reason in the event history.

| Start | Gives | A link into Simple Message |
| --- | --- | --- |
| Block break | `protagonist`, `block`, `location` | `protagonist = protagonist`, filled in |
| Player killed | `killer`, `victim` | The creator chooses, such as `protagonist = victim` |
| Furnace finished | `location`, `item`, `viewers` | There is none, so Continue For Each Member comes first |

Block break exists. The other two events are examples. Continue For Each Member is built and not merged.

- An event about one player names that field `protagonist`. In V1 the events still call it `player`; the chain pull requests rename it. One about two players names both for what they did. `Protagonist` is their type, not a value with that name.
- The input `protagonist` follows from the handler: it is there when a required parameter is a `Protagonist` or a trait that extends `OfProtagonist`, such as `HasChat` or `HasInventory`. `Triggered<SimpleMessageActionEntry>.send(chat: HasChat)` needs someone to talk to, so the entry has the input. Drop Item has it too, since without a place the item falls where that player stands. A Simple Action does not, and a creator can add it there like any other input.
- `coins` is short for `protagonist.coins`, and an error in a chain without a protagonist. `victim.coins` always works, also to write.
- `ContinueForEachMember(who: Var<List<Protagonist>, InteractionContext>)` goes on once for each listed player and gives each way its `protagonist`. It replaces the legacy group trigger. Its own changes are made once, before that, and are about whom the chain ran for so far. A player who is listed twice goes on once. Behind it `protagonist` always means the player of that way (built, not merged).
- When the player on a link is held by another engine, that way goes on there with the values of the chain. When they are on no engine, that way stops and the ways beside it go on, also when the entries behind it only change data (decided 2026-12-27). The editor warns when the list of a `ContinueForEachMember` can hold players who are offline, and names the change that [reaches them](stored-data.md#offline-changes).

### Conditions

A condition on the **link** says whether to go this way. A condition on the **entry** says whether it may run at all, whoever links to it, and can read the inputs.

| Wanted | Put it on | Because |
| --- | --- | --- |
| If and else | Two links | Each way has its own condition and values |
| Never pay twice | The entry | Every link shares it, and a new link cannot forget it |
| Only this start needs level 10 | That link | The others stay as they are |
| Use a killer that may be missing | The link | The link fills in the player, so it has to check first |

Both are a yes or a no. False means nothing happens: no action, no changes, and nothing behind it. There is no `otherwise`; the other way is a second link. The order for the links of one entry is:

1. All link conditions.
2. The inputs of the links that are taken. The values of a link that is not taken are never worked out.
3. All entry conditions. The exception is a link to a player on another server: that server reads the book and the condition of the entry when the step arrives there, so an action here can already have run.
4. Then per entry: its action, its changes, its next links.

The first three are read at one moment, from the content that is applied when the chain goes on. So when a creator publishes while an entry runs, the chain follows the links as they are after that, each as one version. An entry that chooses among its links chooses from those it was offered, and where the chosen ones lead is read after the choice.

What a chain carries was given under the publication of that moment. A `let` that a creator takes away, or changes to give another type, before the chain goes on can be read by nothing that is published now. So its value stays behind and the chain goes on without it, for a player here and for one on another server, and also when the realm kept it for an event. A `let` that is added at that moment has no value: only the links that read it end, with the reason in the evidence, and those beside them go on. What a handler gives itself is another matter: when its type does not declare that, the step fails.

So of `coins >= 100` to Buy Sword and `coins < 100` to "Too poor" exactly one runs, however much Buy Sword costs. A link sees the changes of the entry it leaves, so an entry that claims something first and then links on `not claimed` never goes that way: decide first, then change.

The entries behind the links of one entry have no order among each other, on one server or across servers. What has to come later goes behind a link of the entry before it.

A step to a player on another server leaves once the realm decided what this server stored so far, and that server waits until it has seen as much. So it never reads older data than the chain left, or takes a new party for a dropped one. Nothing else waits for it. When this takes longer than a delivery may, the step does not run and the trace says `data_behind`.

- A random gate leaves out a link whose condition is false before it draws.
- A condition that cannot be read closes only its own way. The history records it, and the ways beside it go on.
- The engine checks both conditions before a handler is asked, so an extension cannot forget them. The event history says which link or entry was skipped.
- A condition is checked before the action, a [requirement](stored-data.md#requirements) when the changes are saved. Only the last is certain: coins can be spent elsewhere right after a condition was checked.

### Firing and `Triggered`

Following a link emits an ordinary `TriggeredEvent<E>(resource, entry, identity)` event, queued like `emit`, with the chain's context beside it the way an origin travels beside an event. The context belongs to the chain, not to one event: a running step keeps adding to it after the event, and the event that started the chain is one of its records, so the event holds only catalog values. Two starts are equal when their event and context are, and equal starts count once only straight behind an event the player causes ([tick pipeline](#tick-pipeline)). A handler's receiver is `Triggered<E>`, the scope the engine builds from that event, the chain's context and its own entry reader when it runs the handler, so a `Triggered<E>` can always read its entry and an engine that receives the event binds its own reader. An `outcome` parameter on such a handler is `Outcome<TriggeredEvent<E>>`. `Triggered<E>` is the scope its handler reads through ([Reading entry values](#reading-entry-values)), so `complete()` takes the context from it. Its `identity: Identity?` field is the protagonist the link filled in, or whoever the chain ran for when the entry has no such input. It is the event's subject, and empty when the chain is about nobody. In V1 it is still always set. The field is not named `subject`, since every record's presentation scope has a `subject` member.

- An **action** entry's handler on `Triggered<E>` does its work and calls `complete()`.
- Linking into a **step** entry starts it; whoever ends the step (`running.complete()`) goes on through the next links. Steps, interactions, clashes, and rejoin are in [interactions.md](interactions.md). None of them is built, and they are designed again as a whole in their own topic, so do not build from what this record says about a step, `Running` or `running.complete()`.
- A **start** is an ordinary handler on an event that begins a chain from its entry:

```kotlin
@Rule
suspend fun <E : Event> E.start(entry: Candidate<EventEntry<E>>) {
    if (entry.condition()) entry.fire(produced())   // the event, for the entries behind it
}
```

That shared handler serves most events ([Event entries](#event-entries)); `event.message.contains("hello")` in the condition replaces the legacy chat entry. An extension can write its own start the same way. Extra needs are extra parameters (traits, stored values, mirrors). Entries stay plain data; the handler only says it started, the core follows the links. **The `protagonist` of an entry decides whether its book applies** (decided 2026-12-27): `fire` checks the book of the entry a link leads to for the protagonist that link fills in, and skips the link when it does not apply ([book-composition.md](book-composition.md#conditions)). So when a killer is level 12, the victim level 3, and the book is for level 10 and up, the link with `protagonist = killer` is taken and the one with `protagonist = victim` is not. An entry without an input `protagonist` is asked for whoever the chain runs for, and one that runs for nobody always applies. In V1 the subject of the event still decides for all its links. `@EventSubject` stays, to say whom an event is about.

Forwarding a start into a running interaction is not built. It belongs to [interactions](interactions.md), which are designed again as a whole.

`Candidate<E>` scans the published entries of type `E`, like legacy `Query<Entry>`.

### Context

Context is a typed bag of values that passes along the chain. An entry can add to it, and take away from it.

- **What an entry gave** is keyed by that entry and the name (`smith_question.chosen.index`, short form `chosen.index` when only one is reachable). A second visit to the same entry replaces what it gave before.
- **Chain wide records** are keyed by type and describe the chain as a whole (its [seed](#the-seed-of-a-chain), the interacting entity instance). The newest wins.
- **What a link filled in** is kept by the entry it led to and the input, so that entry and all behind it can read it. A later visit to the entry replaces it.
- **What a drop removed** (built and not merged) is gone for everything behind it, see [What is dropped leaves the chain](stored-data.md#what-is-dropped-leaves-the-chain).

An entry declares what it gives through `produces { }` in its `dynamic()` ([formula-language.md](formula-language.md)); a Kotlin entry gets that call generated from its declaration. It always gives what it declares. A value that can be missing has a type that says so, such as `Item?`. An extension's entry declares what it takes away beside it.

Every top level `let` in an entry's `changes` goes on to its links too (built, not merged), also from the changes of a start, but not to its `refused` links ([formula-language.md](formula-language.md#changes-fields)).

Steps keep their context on the step (stored, so it survives server moves) and can add to it while running.

### The seed of a chain

Every event gets an `OccurrenceId` from its `Sink`, or from the runtime when code emits it or a follow up raises it. It is the same id its [evidence](live-gameplay-and-editing.md) is recorded under, whether or not anybody inspects it, and an engine that receives or observes the event keeps it. It travels in the context of that event's handlers, never as an event field, and a chain keeps the one that started it. The first link a candidate fires turns it into the chain's seed: a stable id over the occurrence, the entry and the protagonist, if there is one. A way that goes on for another player gets a seed of its own. From there:

| What | Rolls |
| --- | --- |
| Two entries on one event, or one entry for two players | Apart |
| Fields read along one chain, also after a loop | The same |
| `random()` in a handler, such as the draw of a gate | Again at each step |
| One link fired several times by one step | Each start apart |
| Equal starts straight from the links of two events in one tick that the same player causes | They count once, and roll as the first |
| Other equal starts in one tick, such as two variable changes or two ways that meet later in a chain | Each runs, and rolls apart |

The seed takes no part in whether two starts are equal, so an autoclicker still starts a chain once although every click has a seed of its own. The realm rolls the condition of a stored event from the key of its work.

### Changes and `complete`

`Linking` alone is an entry whose changes something else makes, such as a [variable event](stored-data.md#reacting-to-a-variable), a [deadline event](stored-data.md#waiting-for-a-moment-in-a-variable) or a [calendar event](stored-data.md#running-on-a-schedule) on the realm. It starts its links from the result it is told: `entry.follow(result)`.

`Changing` without `Linking` is an entry that picks where the chain goes, so it has no plain triggers. It hands over its pick: `complete(ways) { possible -> ... }` makes the changes and then goes on through what was picked, once for each time a link is in there. The random gate is one:

| Random gate | Does |
| --- | --- |
| `links` | Each link with its weight. After the changes of the gate, a link whose condition is false is left out, and then the weights of the others are read. Two links to one entry count as two. For each pick, the chance of a link is its weight out of the total weight of the links that can still be picked. A weight of 0 or less is never picked. |
| `draw` | `Distinct` picks each link at most once, so each next pick is among the links that are left. `Repeated` picks among all of them each time, and starts a link once for each time it is picked. |
| `amount` | How many it picks. Fewer when nothing is left to pick. A `Repeated` draw picks at most 512 (`MAX_REPEATED_PICKS`), which bounds the work when a formula gives a runaway amount. Asking for more is not refused. |

The changes are made once for each time the gate runs, however many links it picks. With nothing to pick, they are still made and the chain ends. The gate picks with the same `weightedRandomOrNull` that formulas use, so there is one implementation of a weighted choice.

`changes` replaces legacy modifiers. The chain goes on through `refused` when the changes are refused, and also when the action itself refuses, such as Give Item with too little room. Such an action makes no changes. `triggers` are not followed in either case. The action runs before the changes of its own entry, so to pay first, put the guarded payment on a Simple Action in front and give the money back behind the `refused` links of the action ([node-10.md](node-10.md#chain-outputs-and-refusals)). An entry without refused links tells the player why. When it has some and their conditions are all false, it stays silent. In both cases the chain ends there and the event history records the refusal. The event result stays `Done`, since the entry did run. `complete()` applies the changes and then follows the links, as legacy did, so the next entry sees the changes.

Extra update fields (dialogue options) are applied the same way: `option.changes.attempt()`, then the option's links unless refused. What `attempt()` commits and how the realm handles conflicts is in [stored-data.md](stored-data.md).

### Chain: not proven

- **Built and not merged:** conditions, link records, inputs, values on a link, a player per link and chains without a protagonist. See [build-graph.md](build-graph.md) for the state.
- **Not built:** copying a part of a chain, and an extension's entry that takes values away.
- **What reads as nullable in V1.** There an output that only some ways bring reads as nullable. The chain pull requests make that an error, with an input as its fix. An output that an entry can leave out has a type that may be null.
- **An event about two players.** The link chooses the player in the chain pull requests. No built event has two players yet, so it is proven with test entries only. What such an event entry does by itself is open, see the end of this record.
- **A condition proves something for its own link** (built, not merged). With `killer != null` on a link, the values of that link may use `killer`. It proves nothing for another link or for the entry behind it, and nothing about a stored variable, which can change before the values are worked out. The condition of an entry proves nothing yet for the fields of that entry.
- **A way that goes on at another engine** takes the values of the chain along (built, not merged). It goes to one engine that holds the player, and to the next only when that one did not handle it. Which engine is asked first is provisional, and has to be decided again with account linking.
- **Running twice.** When an entry links to two entries that both link to a third, the third runs twice. The panel should warn.
- **No signal when the player of a link is gone.** That way stops and the graph cannot react to it.

## Event entries

One shared entry serves almost every event (decided 2026-11-04 in the layer 10 rough design). An extension writes the event and its source; the entry, its editor, the filter, cancel, and the chain record come along. The filter is one boolean formula over the event, which is what the vision asks in place of criteria and how [items are already recognized](minecraft-types.md#recognizing-items). Filter fields generated from an event's fields do not work: only 13 of the 30 legacy events have no filter or a plain equal.

`EventEntry` and `CancelableEventEntry` run on the engine, over `PlayerJoin`, `PlayerChat`, `BlockBreak` and every event of layer 10 in the [table below](#legacy-events-and-actions-by-layer). The basic extension also has `IntervalEventEntry` on `Tick`, `SimpleActionEntry`, `SimpleMessageActionEntry`, `RichMessageActionEntry`, `RandomGateEntry` and the actions of layer 10; what is not built yet is in [Event entries not proven](#event-entries-not-proven).

### End to end

A player breaks diamond ore with an iron pickaxe. The break is cancelled, and a message names the location.

**The event and source.** The facts a filter needs sit on the event, because a verdict cannot wait for a mirror. `@TypewriterDisplay` on the event gives the name, icon, and color the entry shows.

```kotlin
@TypewriterType(id = BLOCK_BREAK_TYPE_ID)
@TypewriterDisplay(
    name = "On block break",
    description = "A player breaks a block.",
    icon = "mingcute:pickax-fill",
    color = Color.Hex.YELLOW,
)
data class BlockBreak(
    val protagonist: Protagonist,
    val block: BlockState,
    val location: BlockLocation,
    val hands: Hands?,
) : CancelableEvent
```

`block` holds the type and the properties, such as `lit`. `hands` is null when Typewriter cannot fully read an item in one of them. The source is the one under [`PaperEvents`](#writing-a-source) above.

**The entries, in core.** `E` is the resource's type argument, the same way a `Definition<T>` holds its `T`.

```kotlin
interface CancelableEvent : Event

interface EventContext<E : Event> : InteractionContext { val event: E }

@TypewriterType(id = EVENT_ENTRY_TYPE_ID)
class EventEntry<E : Event>(
    // page, name, placement, triggers, refused, changes
    val condition: Var<Boolean, EventContext<E>>,
) : Linking, Changing

@TypewriterType(id = CANCELABLE_EVENT_ENTRY_TYPE_ID)
class CancelableEventEntry<E : CancelableEvent>(
    // page, name, placement, triggers, refused, changes
    val condition: Var<Boolean, EventContext<E>>,
    val cancel: Var<Boolean, EventContext<E>>,
) : Linking, Changing
```

Their `condition` is their own field, because it reads `event`. It is not the condition of a `Triggerable`, since no link leads to an event.

**The handlers, in core.**

```kotlin
@Rule
suspend fun <E : CancelableEvent> E.rule(
    entry: Candidate<CancelableEventEntry<E>>,
): Verdict = when {
    !entry.condition() -> pass()
    entry.cancel() -> deny(reason) { entry.fire(produced()) }
    else -> pass { entry.fire(produced()) }
}

@Rule
suspend fun <E : Event> E.start(entry: Candidate<EventEntry<E>>) {
    if (entry.condition()) entry.fire(produced())   // the event, for the entries behind it
}
```

**What the creator writes.** Completion after `event.` lists the event's fields.

```
event.block.type == minecraft.block.diamond_ore and event.hands?.main?.stack?.type == minecraft.item.iron_pickaxe
```

**The next entry reads the event.** The entry gives the event as one value named `event`, and its fields can be read straight from the entry's name, which replaces the 14 legacy `ContextKeys` enums. The link into a message fills in its `protagonist` from the event's.

```kotlin
// In core's SequenceChains, for the triggers and the refused links of both event entries.
produces(links) { field("event", EventEntryBind.E) }
```

```
"You cannot break this at ${on_block_break.location}"
```

**The action runs on the player.** Actions stay hand written: the handler reads their fields in its body through accessors, so nothing can be derived.

```kotlin
@Rule
suspend fun Triggered<SimpleMessageActionEntry>.send(chat: HasChat) {
    chat.send(message())
    complete()
}
```

### Creating one in the panel

The palette, the New Element question and the reference picker offer one choice per event an entry can be about. "On block break" takes its name, icon and color from the event, and its description starts with the entry, since both `EventEntry` and `CancelableEventEntry` can be about it. Searching for either name finds it.

The panel reads this from the catalog and names no event type. A type with one open parameter that has a bound gets a choice for each concrete type within that bound. Two kinds of events are left out:

- **Without a description.** The events a panel button sends, such as `UsePosition`, are events too. An event meant for creators therefore says what it is with `@TypewriterDisplay(description = ...)`.
- **With a type argument of their own**, such as `Tick<S>`. Those have their own entries.

A type whose parameters have no bound, such as `Definition<T>`, still shows as unavailable in the palette, because any type fits.

### Own entries stay

Any extension can write its own entry and handler on any event, next to the shared one; both run. Write one when the shared entry's shape is not enough, such as fields of its own. An interval says how often:

```kotlin
class IntervalEventEntry(
    // page, name, placement, triggers, refused, changes
    override val interval: Int,
) : Linking, Changing, TickSubscription

@Rule
suspend fun Tick<IntervalEventEntry>.start(protagonist: Protagonist, entry: Candidate<IntervalEventEntry>) {
    entry.fire(protagonistOutput.of(protagonist))
}

@TypewriterDynamicProvider
object IntervalChains : DynamicProvider {
    override fun Dynamics.register() {
        begins(IntervalEventEntryDefinition.id)              // no link may lead to it
        runsForPlayer(IntervalEventEntryFields.triggers)     // its links give `protagonist`
        runsForPlayer(IntervalEventEntryFields.refused)
    }
}
```

An event about two players needs no entry of its own. It gives both, and each link says for whom it goes on.

### When things go differently

| Case | What happens |
| --- | --- |
| Condition reads a mirror | When `protagonist.hands` is not known yet, the decision waits for it within the [budget of the tick](#threads). When that runs out, the entry passes and starts nothing. This is why the facts for a filter sit on the event. |
| Condition fails at run time | Counts as not met: `pass`, no links fire, logged. |
| Event field renamed in code | The formula gets a check error at publish. |
| Cancel on a non cancelable event | Refused by the bound on the type argument. |
| One exact block | Capture into a `Definition`, then name it in the formula. |

### Legacy events and actions by layer

Of the 30 legacy events, 27 use the shared entry. That includes `PlayerDamaged`, `PlayerKillPlayer`, and `PlayerProjectileHitEntity`: legacy gave them a second link set for the other player, and now a link fills in which player it is for. `StandOnBlock` and `PlayerNearLocation` are one `PlayerMove` event with a condition, so they need no fields of their own and can still cancel (decided 2026-11-05). `FactChange` becomes a `FormulaEventEntry` on `Changed<Watched<Boolean>>` ([live-data.md](live-data.md)). `RunCommand` and `FireTrigger` are commands.

| Layer | Events | Actions |
| --- | --- | --- |
| 4 Events | `PlayerJoin`, `PlayerQuit` (not built; code can use the core event `ProtagonistLeft`, which the panel does not offer), `PlayerChat` (legacy `ChatContainsText` is its entry with a condition on `event.message`), `BlockBreak` | `Simple`, `SimpleMessage`, `ContinueForEachMember` (legacy `GroupTrigger`; built, not merged), `RandomGate` (legacy `RandomTriggerGate` and `WeightedRandomTriggerGate`) |
| 5 Commands | `RunCommand`, `FireTrigger`, `DetectCommandRan` | `ConsoleCommand`, `PlayerCommand` |
| 6 Stored data | | `BulkFactsReset`, `FactsPreset` (both not built) |
| 7 Time | | `Delayed`, `Repeat` (both not built) |
| 8 Mirrors | `FactChange` | |
| 10 Minecraft types | `BlockPlace`, `ConsumeItem`, `CraftItem`, `DropItem`, `PickupItem`, `Fish`, `Interact`, `InteractBlock`, `ChangeWorld`, `Teleport`, `PlayerRespawn`, `PlayerMove`; `BlockBreak` gains its fields | `GiveItem`, `RemoveItem`, `RemoveItemFromSlot`, `SetItem`, `DropItem`, `Teleport`, `ApplyVelocity`, `BurnPlayer`, `AddPotionEffect`, `RemovePotionEffect`, `SwitchServer` |
| 16 Dialogue | | `Message`, `ActionBarSimpleMessage`, `ShowTitle`, `SendToast` |
| 18 Scenes | `PlayerDamaged`, `ClientLoaded` | `PlaySound`, `StopSound`, `SpawnParticle`, `Firework`, `SetBlock`; legacy `Cinematic` becomes the `PlaySceneEntry` step |
| 20 Assets | `ResourcePack` | |
| 21 Entities | `NpcClicked` (legacy `EntityInteract` of the entity extension, not built; `Interact` covers only the air and blocks), `LeashEntity`, `PlayerHitEntity`, `PlayerKillEntity`, `PlayerKillPlayer`, `PlayerProjectileHitBlock`, `PlayerProjectileHitEntity` | |
| 22 Regions, rules | `PlayerDeath` | |

`PlayerMove` holds the `protagonist`, `from`, `to`, and `ground`, the block right under their feet at `to`. Only looking around is no move. A location knows no block types in a formula, so `ground` is a field. A condition covers what legacy needed fields for. The distance to a place in another world is null:

```
event.ground?.type == minecraft.block.gold_block                                   // stand on a block
(event.to.distance(spot) ?: 99.0) < 5 and (event.from.distance(spot) ?: 99.0) >= 5   // walked near a place
```

`SwitchServer` takes a `ServerName`, an open id, so an unknown name is a warning. Nothing reports server names until assets, so until then it warns that there are no reports yet.

### Event entries not proven

- **Generic handlers** run: KSP builds the plan of `fun <E : CancelableEvent> E.rule` with the bound as its event, and the engine reads each published entry's type argument from its compiled resource (`CompiledResourceGraph.typeArguments`), so a `Candidate<CancelableEventEntry<E>>` finds only the entries about the occurring event and a source is served only while such an entry is published (`EventEntriesTest`, `SourceKeysTest`).
- **Generic context** runs: `EventContext<E>` inside a `Var` evaluates with the occurring event as `event`, whose fields it also reads by their own name, such as `protagonist` or `victim` (`EngineEvaluationTest`). In V1 it still gets the subject of the event as `protagonist`.
- **Cost.** Both hand items convert on every event while the source is open. Not measured; `Interact` is the frequent one.
- **Not built yet.** An event about two players, and `PlayerQuit`.

### Open

- A form on top of the condition, likely a presentation with rows for `event.x == value`, gives creators pickers and writes the same formula, so the data does not change. It is wanted during the beta and not for alpha (decided 2026-11-05). Not designed. Until then, 0.9 creators write a formula for what was a form.
- `PlayerMove` runs its condition on every move while an entry uses it. That cost is not measured.

## Commands

A command is something a player has for a while, an event, and data at once; see [commands.md](commands.md).

## Build time checks

KSP rejects `suspend` and effects in a mirror writer, a parameter named like a field of the entry, and an identity that more than one field of the event could fill. Designed, not built: refusing live access in wire verdicts (14), non nullable verdict parameters keyed by a field other than the subject, handlers needing two live anchors, and command nodes whose event fields do not match the path arguments (5). The full check list is in [live-data.md](live-data.md).

## Open

- What an event entry does by itself, its `cancel` and its `changes`, when the event names no `protagonist`, such as a kill. The condition of its book is about a protagonist, and there is none until a link fills one in.
- What `force` does for `/tw fire`, whose inputs are settled in [commands.md](commands.md#other-needs).
