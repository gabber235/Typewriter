# Interactions and runtime objects

How Typewriter runs things that take time for a protagonist: interactions and their steps, local runtime objects, scenes, NPC scope, and preview. Product intent lives in [../vision/interactions.md](../vision/interactions.md); this file says how it works.

**Read this first (2026-12-28).** No part of this record is ready to build from, except [Runtime objects](#runtime-objects).

- **Interactions are designed again as a whole**, in a topic of their own, before node 16 is built: how one starts, how one thing in it leads to the next, how it knows that it is over, and how a creator says all this in a simple way. This covers [Interactions](#interactions), [Clashes](#clashes), [Leaving and rejoining](#leaving-and-rejoining), [Ways out](#ways-out), [Scenes](#scenes) and [Preview and recording](#preview-and-recording). What stands there is input for that design.
- **Holds are replaced by [overrides](overrides.md)** (node 15), which are designed and not built. Where this record still says Hold, read it with [this table](overrides.md#what-replaces-a-hold).
- **Settled** is how an interaction behaves for several players: the table under [Several players in one interaction](#several-players-in-one-interaction). The new design may find another form for it, but not another behaviour.

The new design should first try links with conditions and values, variables with keys, and [configurations](configurations.md) and [overrides](overrides.md). What of those is built is in the [build graph](build-graph.md).

Related files: [overview.md](overview.md) (the primitives), [events-and-handlers.md](events-and-handlers.md) (handlers, verdicts, chains, `Triggered`), [stored-data.md](stored-data.md) (`Stored`, keys, `apply()`), [live-data.md](live-data.md) (mirrors, sessions, routing), [formula-language.md](formula-language.md) (`Var<T, C>`, scopes), [glossary.md](glossary.md).

## Holds

There are no Holds any more (decided 2026-12-28). What a player sees or can do for a while follows from [overrides](overrides.md): each reason is in force while it is true, the most important one shows, and what was underneath is back when all of them end. The rest of this record was written before that and still names Holds, their grace and their snapshots. [What replaces a Hold](overrides.md#what-replaces-a-hold) says how to read it.

What overrides leave to the new design of interactions:

- When a second interaction may start, waits, or takes over ([Clashes](#clashes)). Layers only decide what shows.
- How long what a step shows stays while its chain goes on to the next step. The [half second](overrides.md#switching) in what is shown covers a tiny gap, not a chain that waits for the realm.
- A snapshot that was read as a value, such as where the player stood for a leash. Overrides have no snapshots.

## Runtime objects

A `Runtime` is a mutable live object on one server: never stored, closed automatically together with what created it, such as a `Live` value on this server, and created again after a server move. A handler creates it by returning it and uses it by asking for it as a parameter. Not built.

```kotlin
@Rule
fun Added<NpcRunning>.start(): NpcActivity   // NpcActivity : Runtime

@Rule
fun Tick<EveryTick>.act(activity: NpcActivity) = ...
```

- Returning a `Runtime` replaces the previous one of that type for the same subject.
- A different returned value counts as a change, so everything downstream recomputes.
- A `Runtime` has a creator lifetime. Immutable live values with a demand lifetime are `Live` mirrors instead; see [live-data.md](live-data.md).

## Interactions

An **Interaction** is the running group of steps that one start produced.

### Creation and membership

- An interaction is created when a start fires into an entry that is not a member of a running interaction.
- Membership is computed at publication: every entry reachable from the start through trigger links, crossing book edges.
- When a start fires into an entry that is already a member of a running interaction, the trigger type decides whether it forwards into that interaction. Forwarding is declared by the trigger type (the extension marks it forwardable). Clicking NPC B while talking to NPC A forwards when both are in the same interaction and clashes otherwise.
- An interaction ends when it has no `Running` or `Queued` row left and its chain has settled. Core then clears `InteractionStart`.
- Newest wins among siblings in one interaction: a forwarded click replaces the current dialogue, as legacy.

### Steps

Entries that take time are **steps**: a dialogue, a scene, a delay, a search followed by a click. Instant entries (actions) run inside the interaction without becoming steps.

Firing into a `StepEntry` starts it. An extension writes no start code, no marker type, and no generation. Each start gets a new unique `Step` id, so a late event finds nothing.

```kotlin
interface StepEntry : ActionEntry { val rules: StepRules }

@TypewriterType(id = "...")
data class StepRules(
    val onClash: OnClash = OnClash.Drop,
    val onRejoin: OnRejoin = OnRejoin.Drop,
    val protected: Var<Boolean, StepContext> = Var.Value(false),
    val giveUp: Var<Boolean, QueuedContext> = Var.Value(false),
    val leavable: Var<Boolean, StepContext> = Var.Value(true),   // see Ways out
)

enum class OnClash { Drop, Queue, Replace }
enum class OnRejoin { Drop, RestartStep, RestartInteraction }

interface StepContext : PlayerContext { val elapsed: Duration }
interface QueuedContext : PlayerContext { val waited: Duration }

// Most creators never open this. giveUp is hidden when the entry can never queue.
object StepRulesInspector : StepRulesPresentation {
    override val roles = setOf(PresentationRole.INSPECTOR)
    override val group = FieldGroup("step", "Interruptions", collapsed = true)
    override fun StepRulesPresentationScope.present() {
        onClash.input()
        showIf(onClash.read() eq literal(OnClash.Drop), whenFalse = { giveUp.input() }) {}
        onRejoin.input()
        protected.input()
        leavable.input()
    }
}

@JvmInline value class Step(val id: UUID) : Identity
@JvmInline value class Interaction(val id: UUID) : Identity

// Protagonist, Session, and Engine are holders.
interface Holder : Identity

data class Running<E : StepEntry>(
    @Key val step: Step,
    val interaction: Interaction,
    val entry: E,
    val subject: Holder,
    val context: ChainContext,
    val startedAt: Instant,
) : Stored {
    val elapsed: Duration get() = now - startedAt
}

data class Queued<E : StepEntry>(
    @Key val step: Step,
    val interaction: Interaction,
    val entry: E,
    val subject: Holder,
    val context: ChainContext,
    val queuedAt: Instant,
) : Stored

data class InteractionStart(
    @Key val interaction: Interaction,
    val entry: StepEntry,
    val context: ChainContext,
) : Stored
```

The engine reads time from one clock source (decided 2026-11-18 for [game verification](game-verification/README.md#obligations-on-typewriter)): `now`, `startedAt`, `elapsed`, `waited`, and every `Playhead` read come from it. Production gives the engine the system clock, so step time stays wall clock time and scenes stay on time under lag. A test gives it a clock it advances, so it decides timing exactly, alongside the realm clock a test can advance ([stored-data.md](stored-data.md#due)).

What an extension writes for the smallest step:

```kotlin
class SpokenDialogueEntry(
    /* page, name, placement, inputs, condition, triggers, refused, changes */
    override val rules: StepRules = StepRules(),
    val text: Var<RichText, PlayerContext>,
) : StepEntry

@Rule fun Running<SpokenDialogueEntry>.chat(who: Protagonist) = ChatHold(who)

@Rule suspend fun Confirm.advance(running: Running<SpokenDialogueEntry>) = running.complete()
```

How a `Running<E>` parameter resolves:

| Handler | Runs for |
| --- | --- |
| Event with a `Step` field | That step, if its entry is an `E` |
| Protagonist subject, no `Step` field | One run per step of type `E` they are in |
| `who: Protagonist` on a `Running` derive | Each player the step is for |

Other steps use the same row:

| Need | Code |
| --- | --- |
| A scene ends | `Tick<EveryTick>` comparing the `Playhead` frame with the page's last frame ([scenes.md](scenes.md)) |
| A delay | `Added<Running<DelayEntry>>` writes `DelayDue(step, at) : Due`, and `Elapsed<DelayDue>` completes the step |
| A search and a click | An event handler that takes `Running<E>` and completes it |
| A scene's clock, skip, and pause | `Playhead(@Key step, frame, since, waits) : Stored`, removed with the step |
| A preview | `Simulating(@Key step) : Stored` |

Stored values keyed by a step are removed when the step ends, so step data cannot leak after a crash, a server move, or a hot publish. Everything the protagonist sees is a derive over `Running` plus its entry, so a hot publish updates a running step in place ([live-data.md](live-data.md#hot-publish)).

### Ending a step

```kotlin
@Transaction context(tx: GuardedTransaction)
fun completeStep(step: Step) {
    require(running(step).exists(), "Already ended")
    running(step).clear()
}

suspend fun Running<*>.complete(
    links: List<Link> = entry.triggers,   // an option dialogue passes entry.triggers + option.triggers
    context: ChainContext = this.context,
) {
    when (CompleteStep(step).ensure()) {
        Committed -> links.forEach { it.complete() }
        is Refused -> Unit
    }
}

fun Running<*>.end()   // no links
```

The guard is what makes a double press safe: the second press is refused and fires nothing.

### Variants

Variants (Java chat versus a Bedrock form) are picked by the step when it starts, by adding a different stored value. There is no "most specific handler wins" rule.

### Where step handlers run

Handlers for a step that need only stored data run once, on an engine where the event happened ([events-and-handlers.md](events-and-handlers.md#where-a-handler-runs)); handlers that ask for live traits of a player run on that player's engine. There is no home engine and no single writer (decided 2026-11-03): every stored write is a realm transaction ([stored-data.md](stored-data.md#where-values-live-at-runtime)). When two engines end the same step, the generation check drops the second, and only the engine whose end committed fires the next links.

Interactions stay inside one engine kind. Engines share stored state only through the realm; cross-engine events travel directly between engine inboxes in 9a ([live-data.md](live-data.md#routing)).

## Clashes

The step system does not limit anyone to one at a time. Any number of steps and interactions run together. Two clash only when they need the same Hold type for the same protagonist. A `Hold` counts for a step when its derive is on `Running<E>`, or on content (an element, such as a scene track) and asks for a `Live` made on that `Running<E>` ([scenes.md](scenes.md#clashes-for-page-content)); a `Live` value from a step never clashes.

An incoming step counts every Hold type its derives can return. A running step counts what it holds now, so a released Hold can be taken. If a step later wants a Hold that someone took, its own `onClash` applies.

```kotlin
@JvmInline value class HoldType(val id: TypeDefinitionId)

data class HeldBy(val interaction: Interaction, val priority: Int, val protected: Boolean)

// Written by core at tick end.
data class Held(
    @Key val who: Protagonist,
    val holds: Map<HoldType, HeldBy>,
    val settled: Set<Step>,
) : Live

fun holdTypes(entry: StepEntry): Set<HoldType>   // from KSP: Hold return types of derives on Running<E>

fun blockers(
    held: List<Held>,
    mine: List<Running<*>>,
    types: Set<HoldType>,
    self: Interaction,
): List<HeldBy> {
    val now = held.flatMap { h -> types.mapNotNull { h.holds[it] } }
    val starting = mine.filter { row -> held.none { row.step in it.settled } }
        .filter { (holdTypes(it.entry) intersect types).isNotEmpty() }
        .map { HeldBy(it.interaction, it.entry.priority, protected = true) }
    return (now + starting).filter { it.interaction != self }.distinct()
}

sealed interface Decision {
    data object Begin : Decision
    data object Drop : Decision
    data object Queue : Decision
    data class Replace(val ended: List<Interaction>) : Decision
}

fun decideClash(rules: StepRules, priority: Int, others: List<HeldBy>, ahead: Boolean): Decision {
    if (others.isEmpty() && !ahead) return Decision.Begin
    return when (rules.onClash) {
        OnClash.Drop -> Decision.Drop
        OnClash.Queue -> Decision.Queue
        OnClash.Replace -> when {
            others.isEmpty() || others.any { it.protected } -> Decision.Queue
            others.any { it.priority >= priority } -> Decision.Drop
            else -> Decision.Replace(others.map { it.interaction }.distinct())
        }
    }
}

@Rule
fun <E : StepEntry> Triggered<E>.start(
    held: List<Held>,
    mine: List<Running<*>>,
    waiting: List<Queued<*>>,
) {
    val interaction = chain.interaction ?: forwardInto(mine) ?: Interaction(uuid7())
    val step = Step(uuid7())
    val types = holdTypes(entry)
    val others = blockers(held, mine, types, interaction)
    val ahead = waiting.any {
        it.interaction != interaction && (holdTypes(it.entry) intersect types).isNotEmpty()
    }
    val row = Running(step, interaction, entry, subject, context, now)
    val _ = when (val decision = decideClash(entry.rules, entry.priority, others, ahead)) {
        Decision.Begin -> BeginStep(row, siblingsOf(mine, types, interaction))
        Decision.Queue -> QueueStep(Queued(step, interaction, entry, subject, context, now))
        is Decision.Replace -> ReplaceAndBegin(decision.ended, row)
        Decision.Drop -> return
    }.attempt()
}

@Transaction context(tx: Transaction)
fun beginStep(row: Running<*>, siblings: List<Step>) {
    siblings.forEach { running(it).clear() }
    interactionStart(row.interaction).setIfAbsent(InteractionStart(row.interaction, row.entry, row.context))
    running(row.step).set(row)
}

@Transaction context(tx: Transaction)
fun queueStep(row: Queued<*>) {
    interactionStart(row.interaction).setIfAbsent(InteractionStart(row.interaction, row.entry, row.context))
    queued(row.step).set(row)
}

@Transaction context(tx: Transaction)
fun replaceAndBegin(ended: List<Interaction>, row: Running<*>) {
    ended.forEach { interactionStart(it).clear() }   // its steps end with the identity
    interactionStart(row.interaction).setIfAbsent(InteractionStart(row.interaction, row.entry, row.context))
    running(row.step).set(row)
}
```

Rules:

- `Replace` wins only against a lower priority, and ends the whole running interaction, so it can simply be started again later.
- `Replace` against a protected step becomes `Queue`.
- `protected` is a formula on the step, read while it runs (`elapsed` is in its context). It covers only what the step holds now.
- A step's chain stays protected until it settles. See [what overrides leave open](#holds).
- Server wide events are normal steps; the creator decides per event through the clash field.

### The queue

```kotlin
fun decideQueued(row: Queued<*>, others: List<HeldBy>): Decision = when {
    others.isEmpty() -> Decision.Begin
    row.entry.rules.onClash != OnClash.Replace -> Decision.Queue
    others.any { it.protected } -> Decision.Queue
    others.any { it.priority >= row.entry.priority } -> Decision.Queue
    else -> Decision.Replace(others.map { it.interaction }.distinct())
}

data class Ready(@Key val step: Step, val decision: Decision) : Live

// Reruns on any change of Held, so a queue also moves when a blocker stops being protected.
@Rule
fun Queued<*>.ready(held: List<Held>, mine: List<Running<*>>, waiting: List<Queued<*>>): Ready? {
    val types = holdTypes(entry)
    val older = waiting.any {
        it.queuedAt < queuedAt && (holdTypes(it.entry) intersect types).isNotEmpty()
    }
    if (older) return null
    val decision = decideQueued(this, blockers(held, mine, types, interaction))
    return if (decision == Decision.Queue) null else Ready(step, decision)
}

@Rule
fun Added<Ready>.begin(row: Queued<*>) {
    val _ = when (val decision = value.decision) {
        Decision.Begin -> BeginQueued(row)
        is Decision.Replace -> ReplaceAndBeginQueued(decision.ended, row)
        else -> return
    }.attempt()
}

@Transaction context(tx: Transaction)
fun beginQueued(row: Queued<*>) {
    queued(row.step).clear()
    running(row.step).set(Running(row.step, row.interaction, row.entry, row.subject, row.context, now))
}

@Transaction context(tx: Transaction)
fun replaceAndBeginQueued(ended: List<Interaction>, row: Queued<*>) {
    ended.forEach { interactionStart(it).clear() }
    queued(row.step).clear()
    running(row.step).set(Running(row.step, row.interaction, row.entry, row.subject, row.context, now))
}

// waited reads now, so this rechecks on the timer.
data class GaveUp(@Key val step: Step) : Live
// A step whose book no longer applies leaves too (book-composition.md).
@Rule
fun Queued<*>.gaveUp(context: QueuedContext) =
    if (entry.rules.giveUp(context) || !entry.appliesTo(subject)) GaveUp(step) else null

@Rule
fun Added<GaveUp>.leave(row: Queued<*>) {
    val _ = LeaveQueue(row.step).attempt()
}

@Transaction context(tx: Transaction)
fun leaveQueue(step: Step) {
    queued(step).clear()
}
```

- A queued step never drops: it begins, replaces, or waits. Only `giveUp` removes it, for example `waited > 10s || !protagonist.inRegion(arena)`. It also ends when its book stops applying or its interaction ends.
- The oldest queued step for a Hold type goes first, whatever its priority.

### Clashes: not proven

Nothing compiled or ran.

- **Accessor forms.** `running(step).exists()` and `setIfAbsent` on these rows are assumed.
- **Ending an interaction's rows.** "Its steps end with the identity" needs `interaction` as a key of `Running` and `Queued`, or a listing in the transaction. The plan decides.
- **Settled across engines.** A chain on one engine, a Hold on another.
- **`Held` for `Session` and `Engine` holders.** An `Engine` subject has no `who` to iterate, so only `server: Engine` derives run. First use is layer 18 or 21.
- **`protected` always watched** while a step runs, and queued priority read at decision time.
- **A generic stored index by `E`**, and an entry deleted while running (core ends the step with no links).
- **Chain settle** needs a counter across guard waits.
- **Static needs are cautious.** A camera used only at minute 5 clashes at the start.
- **Realm latency** on every step start, skip, and end.

## Leaving and rejoining

The step rule `onRejoin` says what happens to running steps when the protagonist leaves and returns:

| Value | Effect |
| --- | --- |
| `Drop` (default) | The step ends on leave, like legacy teardown on quit |
| `RestartStep` | The step starts again with its stored context, a new `Step`, and a new `startedAt` |
| `RestartInteraction` | The interaction starts again from its start |

With several branches running, the strictest wins: `Drop`, then `RestartInteraction`, then `RestartStep`.

One core handler implements return, so extensions write nothing for resume:

```kotlin
@Rule
fun SessionArrived.rejoin(steps: List<Running<*>>, starts: List<InteractionStart>) = ...
```

It takes the strictest `entry.rules.onRejoin`; `RestartStep` fires `Triggered(row.entry, row.subject, row.context)` again, which makes a new `Step` id. While the protagonist is away, live handlers simply do not apply because their parameters cannot be resolved.

A server move is a leave and a rejoin, and the step's `onRejoin` applies. There is no separate "continue" choice and no follow setting.

## Ways out

Layer 17 rough design, decided 2026-11-06. Replaces legacy interaction bounds (`InteractionBound`, `InteractionScope` on `origin/develop`). A legacy bound bundled four needs in one object; three of them are existing primitives here:

| Need | Legacy | Here |
| --- | --- | --- |
| Effects while it runs: camera locked, slow down near the edge | `LockInteractionBound`, `PlayerRadiusInteractionBound.updateZoom` | [Overrides](overrides.md) under an audience |
| Don't break things: no dropping the quest item | `DropItemInteractionBound` | A verdict while a hold exists, like `ChatSent.block` ([dialogue.md](dialogue.md)); the quest item is layer 23 |
| A way out: walk away, a command | `interruptInteraction()` and `interruptTriggers` | A way out entry and `LeaveAsked` |
| Whether leaving is allowed now | Implicit: `interaction.priority > bound.priority` gave blocking, otherwise interrupting | `StepRules.leavable`, explicit |

Every way out is explicit. Nothing has one by default, a camera hold included.

Nothing here is built yet. See [Ways out: not proven](#ways-out-not-proven).

### The rule

`leavable` is the player side counterpart of `protected`: `protected` says whether another interaction may interrupt, `leavable` whether the player may leave ([Steps](#steps)). Core keeps each player's running steps:

```kotlin
// Written by core at tick end, like Held.
data class InSteps(@Key val who: Protagonist, val steps: Map<Step, InStep>) : Live

data class InStep(
    val entry: StepEntry,
    val interaction: Interaction,
    val leavable: Boolean,   // the whole interaction: every running step
)
```

`leavable` is interaction wide: one running step that is not leavable blocks leaving. Whether one player who chooses to leave takes the others along is part of the [open](#several-players-in-one-interaction) design; one who loses the connection does not. An interaction for each player, through `ContinueForEachMember`, never has that question.

### Leaving

```kotlin
// The intent, like Confirm. way: the entry whose links fire.
@TypewriterType(id = "...")
data class LeaveAsked(val who: Holder, val way: Linking, val interactions: Set<Interaction>) : Event

@Rule
fun LeaveAsked.leave() {
    val _ = Leave(interactions).attempt()
    way.complete()
}

@Transaction context(tx: Transaction)
fun leave(interactions: Set<Interaction>) {
    interactions.forEach { interactionStart(it).clear() }
}
```

The way out's links start a new chain: legacy `interruptTriggers` (the smith shrugs).

### Lifetime: running audiences

Rules and effects for a stretch of play hang under an audience, so their lifetime is the audience membership and nothing starts or ends them by hand ([live-data.md](live-data.md#audiences)). Next to the formula audience, one new kind is in while one of its steps runs:

```kotlin
data class RunningAudienceEntry(
    override val children: Set<Ref<AudienceTree.Parent, AudienceEntry>> = emptySet(),
    val during: Var<Set<Ref<RunningAudience.Steps, StepEntry>>, PublishScope> = Var.Value(emptySet()),
) : AudienceEntry

@Rule
fun RunningAudienceEntry.inside(
    protagonist: Protagonist,
    @From(Parent::class) inParents: List<InAudience>,
    steps: InSteps,
    during: Set<Ref<RunningAudience.Steps, StepEntry>>,
): InAudience? = ...   // in while one of the steps in `steps` is in `during`
```

`during` is a [link query](formula-language.md#link-fields-as-queries): picked by hand, or `page.elements.filter { it is StepEntry }`. Switching on and off is the audience membership and the steps' `leavable`.

### Gesture ways out

A gesture must block the raw input when leaving is not allowed, so it is a hold with a verdict handler. A way out is an audience child with links:

```kotlin
// Begins a chain, so no link leads to it. It has its own list of links, as TriggerAudienceEntry has,
// because Linking and Changing are sequence entries and an audience entry is on a manifest page.
interface WayOut : AudienceEntry { val onLeave: List<Link> }
// The sketches around this are older: read `way: Linking` as the entry with the links to follow, and `triggers`
// of a way out as `onLeave`. A way out has no inputs, condition, `refused` or `changes`.

// Written by core at tick end, for members inside the way out's audience.
// interactions: those of the steps that put the member in the RunningAudience above it,
// or all of the member's interactions under any other audience.
// allowed: every one of them is leavable (InStep.leavable).
data class Exits(
    @Key val who: Protagonist,
    @Key val way: WayOut,
    val interactions: Set<Interaction>,
    val allowed: Boolean,
) : Live
```

The leash replaces the legacy player radius bound, including its slow down near the edge:

```kotlin
class LeashEntry(
    /* page, name, placement, inputs, condition, triggers, refused, changes */
    override val children: Set<Ref<AudienceTree.Parent, AudienceEntry>> = emptySet(),
    val radius: Var<Double, PlayerContext> = Var.Value(4.0),
) : WayOut

data class Leash(@Key val who: Protagonist, val way: LeashEntry, val radius: Double) : Hold
data class LeashCenter(val at: Position)

// The same shape as PotionEffectEntry.hold.
@Rule
fun LeashEntry.hold(who: Protagonist, inside: InAudience, radius: Double) = Leash(who, this, radius)

@Rule
fun TakeSnapshot<Leash>.center(location: HasLocation) = LeashCenter(location.location)

// A verdict reads cached data only. exit's way key is free, so it iterates.
@Rule
fun PlayerMove.leash(leash: Leash, center: LeashCenter, exit: Exits): Verdict {
    if (exit.way != leash.way) return pass()
    val distance = to.distance(center.at) ?: Double.MAX_VALUE   // null: another world
    if (distance <= leash.radius) return pass()
    if (!exit.allowed) return deny()
    return pass { emit(LeaveAsked(protagonist, leash.way, exit.interactions)) }
}
```

The slow down is a keyed attribute modifier, so another plugin's speed change still applies, and only ours is removed. It is transient (Paper `addTransientModifier`, checked on paper-api 1.21.4), so it is never saved with the player and a crash cannot leave it behind; legacy used `addModifier`, which is saved.

```kotlin
// Minecraft capability trait. Paper: removeModifier(key), then addTransientModifier.
interface HasAttributes {
    fun set(attribute: Attribute, modifier: AttributeModifier)   // replaces one with the same key
    fun remove(attribute: Attribute, key: NamespacedKey)
}

val LEASH_KEY: NamespacedKey = ...      // typewriter:leash
val MOVEMENT_SPEED: Attribute = ...     // minecraft:movement_speed

@Rule
fun PlayerMove.slow(leash: Leash, center: LeashCenter, attributes: HasAttributes) {
    val distance = to.distance(center.at) ?: return
    // edgeSlowdown is legacy calculateZoom: 0 at the center, -0.6 at the edge
    attributes.set(MOVEMENT_SPEED, AttributeModifier(LEASH_KEY, edgeSlowdown(distance, leash.radius), AddMultipliedTotal))
}

@Rule
fun Removed<Leash>.release(attributes: HasAttributes) = attributes.remove(MOVEMENT_SPEED, LEASH_KEY)
```

`Attribute`, `AttributeModifier`, and `NamespacedKey` are in V1 (#684), made for items. A trait that puts a modifier on a player, such as `HasAttributes`, is not ([minecraft-types.md](minecraft-types.md#types-still-to-design)). The modifier also has a `slot`, which only items use. `AddMultipliedTotal` is Paper's `MULTIPLY_SCALAR_1`, what legacy used.

Two leashes under two audiences are the same hold type and keys, so the highest priority wins ([priority](overrides.md#priority)).

### Action way out

Any trigger can end an interaction through one action, so a command, an item, or an NPC click needs no code of its own:

```kotlin
class LeaveEntry(
    /* page, name, placement, inputs, condition, triggers, refused, changes */
    val of: Var<Set<Ref<LeaveSteps.Leave, StepEntry>>, PublishScope> = Var.Value(emptySet()),   // empty: any
) : ActionEntry

@Rule
fun Triggered<LeaveEntry>.leave(steps: InSteps, of: Set<Ref<LeaveSteps.Leave, StepEntry>>) {
    val chosen = steps.steps.values.filter { of.isEmpty() || of.points(it.entry) }
    if (chosen.isEmpty()) return
    if (chosen.all { it.leavable }) emit(LeaveAsked(subject, entry, chosen.map { it.interaction }.toSet()))
    else refuse("You cannot leave now.")   // goes on through its refused links
}
```

`CommandEntry "leave"` ([commands.md](commands.md)) triggers a `LeaveEntry`.

### Key and not ready ways out

Layer 18 adds two ways out ([scenes.md](scenes.md)). `KeyWayOutEntry` offers a key whose press emits `LeaveAsked`, through a `KeyOffer` that carries its press ([dialogue.md](dialogue.md#6-the-key)). `NotReadyEntry` leaves for a player whose preparation in a scene ended `Failed` or `TimedOut`; when leaving is blocked, the player plays on.

### End to end

```
Manifest page "Smith talk"
  RunningAudience "talking"     during = { ask_line, question }   // picked by hand; as a query: book.pages.flatMap { it.elements }.filter { it is StepEntry }
    LeashEntry  radius = 4      triggers -> shrug_line

ask_line   rules.leavable = false
question   rules.leavable = true

CommandEntry "leave" -> LeaveEntry(of = empty)    refused -> cannot_leave_line
```

| Moment | What happens |
| --- | --- |
| Ann starts `ask_line` | `InSteps` has it, so she enters "talking". The leash derive runs, the snapshot saves her spot, and `Exits.allowed` is false |
| She walks 5 blocks | She slows near the edge; past it, the move is denied |
| `question` starts | The same `Leash` continues (same keys); `allowed` is true |
| She walks 5 blocks | `LeaveAsked`: the interaction ends and `shrug_line` fires |
| She leaves "talking" | After the grace, `Removed<Leash>` removes the modifier |
| She types `/leave` during `ask_line` | `LeaveEntry` finds the step not leavable and fires `refused` |

### Ways out: not proven

- **`of.points(entry)`**: matching a running entry against a hydrated link set (a `CompiledResourceKey`, [book-composition.md](book-composition.md#publishing)) has no designed helper.
- **The type of `HasLocation.location`**: the trait does not exist yet; `Position` is assumed, as in the built `PlayerMove`.
- **Cost**: `InSteps` and `Exits` are rewritten at tick end for members of running steps, and `PlayerMove` runs both leash handlers on every move of a leashed player.
- **`RunningAudienceEntry.inside`**: a derive reading a core written `Live` and a publish time link query together; both forms exist, not together.
- **Nothing ran.** It rests on layers 15 and 16, which are not built. Layers 8 and 12 are.

## Contexts

Interaction fields read their inputs and what came before through `InteractionContext`, and one player's `protagonist` through `PlayerContext`; see [formula-language.md](formula-language.md#formula-contexts).

## Several players in one interaction

**The behaviour is settled, how it is built is open.** There are no groups (decided 2026-12-27). A party is a [variable](stored-data.md#variables), and its members are the players whose `party` is that party. Being in a party and being in the same dialogue are different things, so a shared interaction needs a design of its own, as part of rethinking interactions as a whole. Until then this record describes an interaction for one player.

What needs no shared interaction. Of these only the formula audience is in V1, the rest is designed and not built ([build graph](build-graph.md#node-11)):

| Wanted | How |
| --- | --- |
| Something shared, such as a bank | A field of the party ([stored-data.md](stored-data.md#variables)) |
| Everybody who fits a formula, such as all players in this world | A formula audience ([live-data.md](live-data.md#audiences)). A shared number is a variable with the world as key |
| Tell every member something | `ContinueForEachMember` with `club.members`, one chain for each |
| Each member gets the same dialogue, on their own | The same. Each decides their own clashes |

How it should behave (decided 2026-12-27). The new design may find another form for it:

| Moment | What happens | A creator can change it |
| --- | --- | --- |
| Who is in it | A formula, such as `club.members`, that is followed while it runs. Who joins the party halfway comes in and sees the line that is showing | Hand over a fixed list through an input instead |
| Somebody picks an option | `protagonist` is who picked, in the changes and behind the option. When several must press, it is the last who did. In a text it is who reads it | Write another player: `if let leader = club.leader { leader.coins -= 50 }`, or `protagonist = club.leader` on a link with the condition `club.leader != null` |
| Who decides that it goes on | A formula over who pressed and who is in it: anybody, everybody, the leader, most of them. By default the first press counts | The formula |
| One player's connection is lost | The others go on, and the player comes back in at the line that is showing then | Yes: it can also pause until they are back |
| One player is busy in another dialogue | It starts, and the player comes in when they are free | Yes: it can also wait for them |
| It is over | One chain goes on. `ContinueForEachMember` behind it gives one for each player | |
| The party is dropped while it runs | It closes, and nothing behind it runs | |
| The book does not apply to one of them | That player is not in it, the others are | |

What the new design still has to answer:

- What an interaction is once it is more than one dialogue: what starts it, what carries it from one entry to the next, and what ends it.
- How a creator expresses the choices above without a field for each on every dialogue. A configuration that a whole book shares is one candidate.
- What a player who comes in halfway gets of what they missed.
- What becomes of `onRejoin` in a shared interaction. A step drops by default when its player leaves, while here the player comes back in.
- How pausing for one player shows for the others, and how long it lasts.

## Scenes

A scene is a step that plays a scene page: a shared `Playhead`, tracks that derive Holds at the current frame, the camera on a fake entity, and preparation waits. See [scenes.md](scenes.md). The primitive level rules:

- The filming protagonist is hidden from others by packets, so nothing is persisted and nothing needs restoring.
- `CameraHold` takes a snapshot of the protagonist's location and velocity, and restores them at the end. A teleport during the camera is denied into that snapshot, so the protagonist lands somewhere else with one teleport.
- While `CameraHold` is held, the formula member `protagonist.position` reads the camera position. Covers legacy `PlayerPositionOverride` in the context: the override disappears with the Hold.
- Back to back scenes adopt the camera Hold within grace, so the cut has no restore in between.
- A scene has the normal step rule `onRejoin`, so the creator decides. The default is `Drop`, like legacy; `RestartStep` plays the scene again from its start.

## NPC scope

Whether everybody shares an NPC or each player has their own follows from the keys of what runs:

| Keys | Scope |
| --- | --- |
| The NPC | One NPC, the same for everyone |
| The NPC and the protagonist | One NPC per protagonist |

A variable with fields as a key could give a party an NPC of its own. Whether that is wanted is part of the same [open](#several-players-in-one-interaction) question.

The running activity is a `Runtime` and never saved, so a restart or server move starts a fresh one, like legacy. What an NPC looks like and does is a [thing of the game](overrides.md#things-of-the-game), so a quest can change it for a while, also for one viewer. NPC feature details are decided when NPCs are built.

## Preview and recording

A [draft preview](scenes.md#shared-rehearsal-and-recording) evaluates the selected snapshot for the consenting participants. A `Simulating` value identifies the preview. The runtime admits only explicit preview renderers with display and camera controls for those participants. Reuse pure calculations. Keep ordinary step handlers, world actions, cue completion and progression outside preview dispatch. An extension without a renderer shows an unsupported preview. Never rely on a gameplay handler checking `Simulating` to prevent an effect.

Prove this with a reward handler that has no preview check. Playing and scrubbing the preview must never invoke it. Normal gameplay must still award the reward.

There is no content mode concept and no generic content framework. A feature that needs a running mode (capture, pick, an in game editor, recording) builds it from the primitives:

- a stored value keyed by the session is the mode; removing it ends the mode and undoes its holds;
- holds draw the mode and offer its input (input holds);
- a `Runtime` buffers local samples. A move interrupts the shared take and marks incomplete tracks for review. Accepted edits survive the move;
- an authoring `edit` saves ([authoring-writes.md](authoring-writes.md));
- an event from the panel or the game ends or changes it, and its result returns to the session it came from.

Example: the region feature's own corner placing mode (nothing in it is shared with other features).

```kotlin
data class PlacingCorners(@Key val session: Session, val region: RegionEntry, val first: BlockLocation?) : Stored

@Rule
fun PlacingCorners.tool(): CornerToolHold = CornerToolHold(session, region, first)

@Rule
suspend fun Confirm.place(mode: PlacingCorners, player: PaperProtagonist, origin: Origin) {
    val corner = player.targetBlock().fromPlatform()
    if (mode.first == null) {
        val _ = SetFirstCorner(mode.session, corner).attempt()
        return
    }
    val reads = realm.read(setOf(mode.region.target)).reads()
    realm.edit(reads = reads, initiatedBy = origin.principal) {
        mode.region.draft().setShape(Cuboid(mode.first, corner))
    }
    val _ = EndPlacingCorners(mode.session).attempt()
}

@Transaction
context(tx: WriteContext)
fun setFirstCorner(session: Session, corner: BlockLocation) {
    placingCorners(session).first = corner
}

@Transaction
context(tx: Transaction)
fun endPlacingCorners(session: Session) {
    placingCorners(session).clear()
}
```

Writes go through [transaction functions](stored-data.md#transaction-functions).

## Open

- Interactions as a whole, with [several players in one interaction](#several-players-in-one-interaction): see the note at the top.
- A default way out for every conversation needs a query over the whole library; the name of that scope is open.
