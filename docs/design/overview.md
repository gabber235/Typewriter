# Core model overview

Typewriter's runtime is built from seven primitives. Every legacy system (dialogues, cinematics, audiences, NPCs, sidebars, commands, quests) and every vision feature is expressed with them; there is no separate entity or rule system. Audiences are entries of their own in a tree, and who is in one is an ordinary `Live` value. None of the primitives is Minecraft shaped, so the same model serves the Paper engine, the panel engine, and future engines.

This page shows each primitive once and how they fit together. Product intent lives in [`../vision/`](../vision/README.md); the build order lives in [`closed-beta-roadmap.md`](closed-beta-roadmap.md).

## The seven primitives

| Primitive | In one line | Details |
| --- | --- | --- |
| Event and Source | Something happened; a source delivers it, only where demanded. | [events-and-handlers.md](events-and-handlers.md) |
| Handler | A function whose parameter types decide when and where it runs. | [events-and-handlers.md](events-and-handlers.md) |
| Identity and Stored | Saved data by its keys, removed when an identity among them ends. A creator makes it with one kind of entry, the Variable. | [stored-data.md](stored-data.md) |
| Derive | A pure function whose result type decides what it maintains: `Stored` or `Live`. | [stored-data.md](stored-data.md), [live-data.md](live-data.md) |
| Runtime | Local values never saved: `Runtime` objects and `Live` mirrors. | [live-data.md](live-data.md), [interactions.md](interactions.md) |
| Formula | Creator and extension expressions with their own typed language. | [formula-language.md](formula-language.md) |
| Chain | Entries linked to entries. An entry asks for inputs, and each link into it fills them in and can have a condition. | [events-and-handlers.md](events-and-handlers.md) |

A new concept is only added when it is useful in several unrelated scenarios and cannot be expressed with these primitives (or is much more ergonomic than the alternative). Entries keep the v1 shape (`@TypewriterType`, `@TypewriterDisplay`, `page`, `placement`, relation refs, presentation object); the primitives add behaviour next to them.

### Where a capability belongs

Start with the shortest way a creator could express the mechanic in the panel.
Try a definition, a record and ordinary entries. Check the difficult case too,
such as a player logging off or two writers spending the same balance.

- Core owns shared language features and guarantees that every implementation needs.
- Basic supplies convenient types, functions and entries that fit several stories.
  A time range can describe a buff, an auction and a construction period.
- Creator definitions and specialised extensions own the rules of a particular game,
  such as how a stamina bar recharges or who wins a tied auction.

Make the general capability easy to find by the gameplay words creators search for.
Before keeping two routes, name a guarantee or a substantial authoring advantage
that one would lose. See the [node 7 examples](node-7.md#the-experience).

## Event and Source

An event is one type per meaning (`PlayerMove`, `ArmSwing`, `Confirm`, `Tick`). What a delivery can do (decide, change, run on which thread) is typed on the source, not on the event. A source is told the keys some handler could run for (subject and subscription), so it only works for events some handler can actually run for.

```kotlin
Source<E, S>.open(sink: Sink<E>): Serving<S>   // Serving.changed(toServe, closed) per net change of keys or of their entries
```

`emit()` queues an event; it is decided after the current one finishes. See [events-and-handlers.md](events-and-handlers.md).

## Handler

A handler asks for the event plus parameters. If any parameter cannot be resolved, the handler does not apply. The return type decides the phase: a `Verdict` takes part in the decision (allow, deny, change, pass), a `Unit` handler runs after the outcome is applied.

```kotlin
@Rule
fun NpcClicked.talk(running: Running<SpokenDialogueEntry>, mood: Mood) = ...

@Rule
fun Tick<EveryTick>.animate(animating: Animating, chat: HasChat, history: ChatHistory) = ...
```

Parameter types also decide where a handler runs: live traits (`HasChat`, `HasInventory`) pin it to the engine where its subject is live; stored data only lets it run wherever the event happened. See [events-and-handlers.md](events-and-handlers.md).

## Identity and Stored

An identity is something data can be about: `Protagonist`, `Interaction`, `Step`, `Session`, a party a creator made, any published entry (`ResourceIdentity`). A stored value is saved data keyed by identities and removed when any key identity ends, so nothing leaks after a crash, server move, or hot publish.

```kotlin
data class Friendship(@Key val pair: Set<Protagonist>, val level: Int) : Stored
```

`@Key` is sugar for the storage declaration `stored(default, requirements)`, whose key comes from the type. Creators declare the same thing as a `Variable` static entry: keys that say which one it is, and what it holds, which is one value or fields. A variable with fields is also a type, so a party is a `Party` variable and a player points to it with a variable `party`. There are no groups. In V1 a variable holds one value and its keys are identities. The rest is designed and not built ([build graph](build-graph.md)). Writes are transactions committed by `attempt()` as one transaction. Every stored value emits `Added<T>`, `Removed<T>`, and `Changed<T>(old, new)`. See [stored-data.md](stored-data.md).

## Derive

A derive is a pure function over tracked inputs. Its result type decides what the system does with the result.

| Result | Meaning | Details |
| --- | --- | --- |
| `Stored` | Saved; an equal result writes nothing. | [stored-data.md](stored-data.md) |
| `Live` | A computed mirror, demand driven, never saved. | [live-data.md](live-data.md) |

```kotlin
@Rule
fun Running<SpokenDialogueEntry>.chat(who: Protagonist) = ChatHold(who)

@Rule
fun Values<CommandEntry>.contribute(who: Protagonist) = if (available()) ContentCommand(who, resource) else null   // `available` is a field of the entry, read in the body
```

## Runtime

Local values that are never saved. A `Runtime` is a mutable object on one server with a creator lifetime (an NPC activity created on `Added<NpcRunning>`). A `Live` value is an immutable mirror of engine state with a demand lifetime: handlers write it by returning it, and everything downstream recomputes. Live data never notifies on its own.

```kotlin
data class Health(@Key val protagonist: Protagonist, val value: Double) : Live

@Rule
fun Tick<EveryTick>.health(player: PaperPlayerState): Health = Health(player.protagonist, player.health)
```

See [live-data.md](live-data.md) for mirrors, sessions, and routing, and [interactions.md](interactions.md#runtime-objects) for `Runtime` objects.

A variable or a thing of the game, such as a sidebar, can read as something else for a while. That is an **Override**: an entry with a formula that says how long, and layers that say who wins. It is a way to read the primitives above and no primitive of its own. See [overrides.md](overrides.md).

## Formula

Formulas are a separate language from the v1 portable expressions, with their own interpreter in the shared `formula` module. A formula field is `Var<T, C>`: `T` decides what the text may be (a value, a function body, `Changes`), `C` is the context interface whose properties become the context parameters of the formula's function type. Formulas stay pure; `Changes` are applied by the entry.

```kotlin
val text: Var<RichText, PlayerContext>
val changes: Var<Changes, InteractionContext>
```

```
quest.coins += 50
if (quest.coins > 100) quest.rank = gold
```

Handlers and derives read a `Var` field of their entry in the body, through a generated accessor such as `message()` or `entry.condition()`. A parameter named like a field is a build error. See [formula-language.md](formula-language.md).

## Chain

An entry asks for its inputs, and each link into it fills them in. A link and an entry can each have a condition. The core follows the links and emits an ordinary `TriggeredEvent<E>` per linked entry, queued like `emit`. Context is a typed bag of values that passes along the chain. `protagonist` is one of them, not a given. This is built and not merged yet, see node 11 in the [build graph](build-graph.md).

```kotlin
suspend fun <E : Event> E.start(entry: Candidate<EventEntry<E>>) {
    if (entry.condition()) entry.fire(produced())   // the event, for the entries behind it
}
```

An action's handler ends with `complete()`: apply the changes, then follow the links. See [events-and-handlers.md](events-and-handlers.md).

## How they fit together

A typical dialogue, end to end. Steps and interactions are not built and are designed again as a whole, so read this for how the primitives meet and do not build from it:

1. A **source** delivers `NpcClicked`. A trigger **handler** with a `Candidate<E>` parameter matches the entry and fires its links.
2. The **chain** fires into a `StepEntry`. Core starts it: a step inside an **interaction**, stored as a `Running<SpokenDialogueEntry>` row (a **stored** value keyed by the step).
3. While the step runs, the chat is taken, which blocks other chat ([overrides.md](overrides.md#things-of-the-game)). A **derive** over `Running` returns a `Live` view, and handlers on `Added` and `Changed` of that view draw it.
4. The dialogue text is a **formula** that the view derive reads in its body, which is a tracked read, so it stays live through value changes and hot publish.
5. A `Confirm` event reaches `fun Confirm.advance(running: Running<SpokenDialogueEntry>)`, which calls `running.complete()`: it ends the step and then runs `entry.complete()`: the option's `Changes` commit in one transaction and the next links fire.
6. The step no longer takes the chat. When the next step takes it at once the player sees one update, and otherwise the ordinary chat is back.

Interactions and steps are covered in [interactions.md](interactions.md); chat and input in [dialogue.md](dialogue.md). Changing content that existing data depends on goes through [migrations.md](migrations.md). Every type and term is listed in [glossary.md](glossary.md).

## Where things run

| Data | Lives on | Saved |
| --- | --- | --- |
| Stored values, `Due` | The realm; every write is a transaction, also for a running step | Yes |
| What an override makes of a value | Every engine that reads it, from the same formulas; the realm is told what its events need | No |
| `Live` mirrors | The engine that produces them; values demanded across engines are published to the `observations` KV bucket | No |
| `Runtime` objects | One server | No |

Engines share stored state only through the realm; events travel directly between engine inboxes, and so does a step of a chain whose link fills in a player another engine holds ([live-data.md](live-data.md#routing)); interactions do not span engines. A server move is a leave and a rejoin.

## Open

- What `force` does for `/tw fire`.
