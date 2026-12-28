# Book composition

How books connect: a book that applies only to some protagonists, inlets and outlets that relay links across a book's edge, and a book embedded in another book as an entry. Variables, instances, and copies themselves are in [formula-language.md](formula-language.md#book). Layer 31 rough design, decided 2026-11-06.

Built and in V1: the condition of one book, see [Conditions](#6-conditions). Inlets, outlets, the embed, conditions of a book inside a book, and stopping are designed and not built. See [Not proven](#not-proven).

## End to end

Scenario: the Village smith asks "Iron or gold?". The answer starts Fetch quest, a book used as a building block, which asks for the item and waits for it. When it completes, the smith thanks the player for the amount handed in. Fetch quest applies only from level 10. Ann is level 12, Bo is level 4.

### 1. The books

```
Book: Fetch quest
  variables:  item: context(chain: Chain) () -> Item     // per run
              amount: Int = 1                           // at publish
  condition:  protagonist.level >= 10
  page:       started (inlet) -> ask_line -> wait_for_item -> completed (outlet)
                                              wait_for_item -> gave_up (outlet)
  definition: delivered: context(chain: Chain) () -> Int = wait_for_item.handed.amount

Book: Village
  page:       smith_question -> fetch_iron.started
              fetch_iron.completed -> reward_line
              fetch_iron.gave_up -> sorry_line
  fetch_iron: EmbedBook of Fetch quest, InstanceChoice.New(item = smith_question.chosen.item, amount = 3)
  reward_line.text = "Thanks for the ${fetch_iron.delivered} iron"
```

`handed` stands for a record `wait_for_item` produces (`produces(links) { field("handed", Handed) }`).

A book can be the target of a [configuration set](configurations.md#ownership-and-precedence). The realm owns that set. The condition is a book field:

```kotlin
data class Book<V : Record>(
    /* library, title, icon, color, tags, pages, variables, instances, imports */
    val condition: Var<Boolean, BookContext> = Var.Value(true),
) : Resource

// formula context of a book condition; book variables arrive through scope like in any entry
interface BookContext { val protagonist: Protagonist; val engine: Engine }
```

### 2. Inlets and outlets

An inlet and an outlet are named relay points on a page. Seen from the book they sit in, a link comes into the book through an inlet and leaves it through an outlet. They are not triggerables and have no handler: they take the shape of what they connect, and publish removes them.

```kotlin
// authored only; publish removes both
data class BookInlet(
    /* page, name, placement */
    val through: Set<Ref<RelayThrough.Inlet, Resource>> = emptySet(),
) : Element

data class BookOutlet(/* page, name, placement */) : Element   // only linked into

@TypewriterRelationFamily(RESOURCE_RELAY_FAMILY_ID)
interface Relaying

const val RESOURCE_RELAY_FAMILY_ID = "resource.relay"

@ReferenceContract(RELAY_THROUGH_RELATION_ID)
interface RelayThroughContract : Relaying {
    interface Inlet : One<BookInlet>
    interface Target : Many<Resource>   // any entry, manifest element, or other resource
}
```

The module declares `@TypewriterTypeImports(Resource::class)`, as the codegen fixture `universal_resource_endpoint.kt` does. A relation in the `resource.relay` family is read through a `relaying` getter next to `ownsResources` and `isAcyclic` (`RelationContract.kt`).

**One validity rule:** a link to or from a relay is valid when every link it becomes after rewiring is valid.

- A link into an inlet fits when it would fit every resource the inlet's `through` targets.
- A link from an outlet fits when every link into the outlet could point there directly.
- The relation of a rewired link comes from the side that is not a relay.
- An endpoint in the `resource.relay` family accepts any resource. `Resource` is not readable as a catalog type (KSP drops it as a parent), so this is the predicate's job, not `isReadableAs`.

The rule is one shared predicate, used wherever a link target is checked today: `ResourceValueMapper.judgeLink`, which the graph's `LinkJudgements` runs for every stored link (`source_resource_type_mismatch`, `target_resource_type_mismatch`, `binding_target_type_mismatch`), `RelationReads.accepts`, `RealmGraphFacts.linkCapacityOf`, search, and the panel's `linkTargets`. It records reads of the relay's links, so editing an inlet's `through` rechecks every link coming in.

A link from an inlet to an outlet passes straight through, and rewiring repeats. A loop across books is a publish error.

### 3. The embed

An embed places a book inside another book as one entry. Its fields come from the embedded book through `bind`, live while editing, not at publish ([formula-language.md](formula-language.md#bind)).

```kotlin
class EmbedBook<V : Record, I : Record, O : Record>(
    /* page, name, placement */
    val book: Ref<EmbeddedBook.Embed, Book<V>>,
    val instance: InstanceChoice<V>,
    val inlets: I,    // one back link field per inlet of the book: links into the book
    val outlets: O,   // one link field per outlet of the book: links out of the book
) : Entry

sealed interface InstanceChoice<V : Record> {
    data class New<V : Record>(val values: V)                // a new instance; shows every variable
    data class Existing<V : Record>(val keys: Set<String>)   // one or more listed instances
    class All<V : Record> : InstanceChoice<V>                // every listed instance
}
```

- `V` is the embedded book's own variables type. A bind computes `derived(embed, "V")`, the embed's own id, so sharing the book's type needs a bind that answers an alias of the book's `V`; the catalog already takes an alias (`DerivedTarget.Plain`), the bind builder has no way to give one yet.
- `I` and `O` are derived from the book's inlets and outlets.
- An outside link names the inlet through the existing `opposite` path, so both sides are stored, as for any link authored on both sides (`ResourceValueMapper.kt:215-227`):

```kotlin
smith_question.triggers   = [Link(to = Ref(fetch_iron, opposite = [inlets, started]))]
fetch_iron.inlets.started = [Ref(smith_question, opposite = [triggers])]
```

A book's instances are its listed instances plus every `New` embed of it. A book with none of either has exactly one root copy. So a book embedded with `New` never also runs by itself. A `New` embed's path is its name below the embedding copy's path: `["fetch_iron"]`, or `["riverside", "fetch_iron"]` when Village lists `riverside`. A path that two instances share is a publish error.

### 4. Publish

Publish makes the copies ([formula-language.md](formula-language.md#copies-at-publish)) and rewires every link through a relay to the link it stands for. No relay and no embed is compiled.

```
// authored
smith_question.triggers  -> fetch_iron.inlets.started     // in Village
started.through          -> ask_line                      // in Fetch quest
wait_for_item.triggers   -> completed                     // in Fetch quest
fetch_iron.outlets.completed -> reward_line               // in Village

// published, relation = triggers in both
CompiledEdge((smith_question, [])            -> (ask_line,    ["fetch_iron"]))
CompiledEdge((wait_for_item, ["fetch_iron"]) -> (reward_line, []))
```

- A rewired edge keeps the non relay side's location and has `second_location = null`, because a relay holds no opposite field.
- An inlet with two targets turns one authored link into two published links. A `One` field through it is therefore a link error, caught by the validity rule.
- `Existing` and `All` make no copies: their links fan out to the listed instances' copies.
- Hydrated links come from these edges, never from the authored `Ref`, which holds only a `ResourceId` ([formula-language.md](formula-language.md#copies-at-publish)).

### 5. Values in and out

**In:** a variable whose type is a function with `chain` in its context is filled per run. The value is written where the embed sits, so `smith_question.chosen` resolves in Village (the short form `chosen` walks back from the embed). The link from `smith_question` carries the chain into `ask_line@fetch_iron`, so `wait_for_item` still finds `chosen` when it calls `book.item`.

```
// wait_for_item, a field of an entry in a chain, so it can read what the chain brings
held(book.item) >= book.amount
```

A formula without `chain` in its context (a manifest element, the book's `condition`) cannot call `book.item`: a type error while editing. Only `New` embeds can pass per run values; listed instances get theirs from the book's own list.

Links carry values (accepted 2026-12-27, built and not merged, see [build-graph.md](build-graph.md)), so there are two ways in, and what the value is for decides which. This is a proposal that adds no new concept, not yet tried on real books:

| The value | Where it is written |
| --- | --- |
| Belongs to this use of the book, such as what the smith wants fetched | A book variable, on a `New` embed. The whole book reads it as `book.item`, also when it comes from the chain. A listed instance has its values in the book's own list |
| Is asked for by the entry behind the inlet, such as `protagonist` or an `amount` | An input, on the link into the inlet, as on any link |

An inlet has no inputs of its own to declare. It takes the shape of what it connects, so a link into it shows the inputs of the entry behind it, and the same name and type is filled in.

- **The link that leads to an entry fills its inputs**, or the link into the inlet in front of it. A link into an outlet fills nothing, because the book cannot know what comes after it. The link out of the embed does, and reads the exports and what else the chain knows. So exactly one link has the values, also when an inlet leads straight to an outlet.
- **Every condition on the way must hold**: the one on the link into an outlet and the one on the link behind it.
- **Two targets** show the inputs of both, one field for each name. One name with two types is an error on the inlet.
- **Two links that bring a different `item` to one embed** make reading it there an error, like any value that only some ways bring. The fix stays outside the book: a Simple Action before the embed with an input `item`, which the embed reads.
- **A needed input on the entry behind an inlet** is asked from every link into the book, so adding one later breaks those links until they fill it in. Give it a type that may be empty, or a book variable with a default, when others already use the book.

**Out:** the book decides what leaves it through a `Definition` with a function type, which is exported by default. An embed exposes its copy's exports like an import of one instance: `fetch_iron.delivered`. The link from `completed` carries the chain to `reward_line`, so the chain still holds `wait_for_item`'s record. If `reward_line` can be reached without passing through the book, reading `fetch_iron.delivered` there is an error, like any value that only some ways bring. An input on `reward_line` fixes it ([events-and-handlers.md](events-and-handlers.md#inputs-and-values)). With `Existing` holding several keys or `All`, the caller picks one like an import: `town_intro.riverside.greeting`.

Nothing outside a book names an entry inside it: renaming `wait_for_item` never breaks Village.

### 6. Conditions

The event core builds conditions over one book (decided 2026-11-22, built in the live content slice): `Book.condition`, `BookContext` (`protagonist`, `engine`), and applies-to over the element's one book, in `Candidate` and `fire`. A book is a compilation unit, so it publishes as its own shard and an engine reads a published entry's book condition from the publication. A book's condition is the engine graph query `BookApplies(book, protagonist)`, read through the same value read as entry values, and kept for every held protagonist (`HeldBookConditions`). A book with no condition applies to everyone. It fails closed: a condition that fails to evaluate, or a book missing from the publication, applies to nobody. A read with no answer yet is no failure; it fails the query until the input arrives and reruns it. A session subject is asked about its protagonist; an engine subject, or none, gets every entry. Instance paths below stay in 31a.

An element applies to a protagonist when every book on its instance path applies: `ask_line@["fetch_iron"]` needs both Village's and Fetch quest's conditions. Each copy knows its books, set at publish.

```kotlin
fun Element.appliesTo(who: Protagonist): Boolean   // every book on the path, BookContext(who, engine)

fun Element.appliesTo(subject: Holder): Boolean = when (subject) {
    is Protagonist -> appliesTo(subject)
    is Session -> appliesTo(subject.protagonist)   // a connection gets what its protagonist gets
    else -> true   // Engine: content without a protagonist always runs
}
```

When a book does not apply, its content acts as if it does not exist for that protagonist. Core filters in four places:

| Place | Effect |
| --- | --- |
| `Candidate<E>` | No run for an entry that does not apply to the subject ([events-and-handlers.md](events-and-handlers.md#resolution)) |
| A link | One into an entry that does not apply to the `protagonist` it fills in is skipped (built, not merged; in V1 the subject of the event decides for all links) |
| A derive with an entry or `Running` receiver and a `who` parameter | Runs only for players the entry applies to, so what it shows never appears. An [override](overrides.md#the-book) asks its `protagonist` in the same way |
| `Queued.gaveUp` | A queued step whose entry no longer applies leaves the queue ([interactions.md](interactions.md#the-queue)) |

In an interaction that several players [share](interactions.md#several-players-in-one-interaction), a player the book does not apply to is not in it, and the others are. Stored data of a book that does not apply is kept, unused.

Demand: every conditional book's condition is watched for every protagonist this engine holds, from the moment its session is claimed ([live-data.md](live-data.md#demand)). A `Var.Value(true)` condition is no formula and costs nothing.

### 7. Stopping

When a condition turns false mid interaction, the part from that book stops at once. Interactions are designed again as a whole in their own topic, so do not build from this section or from the parts of the example that wait for a player.

```kotlin
data class BookGone(@Key val step: Step, val whole: Boolean) : Live

@Rule
fun Running<*>.bookGone(start: InteractionStart): BookGone? = when {
    !start.entry.appliesTo(subject) -> BookGone(step, whole = true)
    !entry.appliesTo(subject) -> BookGone(step, whole = false)
    else -> null
}

@Rule
fun Added<BookGone>.stop(row: Running<*>) {
    val _ = StopForBook(row, value.whole).attempt()
}

@Transaction context(tx: Transaction)
fun stopForBook(row: Running<*>, whole: Boolean) {
    if (whole) interactionStart(row.interaction).clear() else running(row.step).clear()
}
```

- `start` is filled from `Running.interaction`, the key of `InteractionStart`.
- `whole`: the book the interaction started in no longer applies, so the whole interaction ends with its identity. Otherwise only the step from the embedded book ends, and its links do not fire.
- When several players share the interaction, the one the book stops applying to leaves it, and the others go on ([interactions.md](interactions.md#several-players-in-one-interaction)). How that is built is part of the new design.

### 8. The whole run

1. Ann clicks the smith. `smith_question` runs and produces `chosen = iron`.
2. Its link, published as `smith_question -> ask_line@["fetch_iron"]`, fires. Ann is level 12, so `fire` follows it.
3. `ask_line` asks for 3 iron; `wait_for_item` reads `book.item`, which calls `smith_question.chosen.item` with Ann's chain.
4. Ann hands in 3 iron. `wait_for_item` produces `handed` and its link `-> reward_line@[]` fires.
5. `reward_line` says "Thanks for the 3 iron" through `fetch_iron.delivered`.

Bo clicks the smith: `smith_question` runs, but `fire` skips `ask_line@["fetch_iron"]` for him.

## When things go differently

| Case | What happens |
| --- | --- |
| Ann's level drops to 9 while she waits for the item | `BookGone(whole = false)`: the Fetch quest step ends, no outlet fires |
| Ann gives up in the queue | `gave_up` fires and `sorry_line` runs |
| Town intro lists `riverside` and `hillfort`, condition `protagonist.town == book.town`, embedded with `All` | One link reaches both copies; `fire` follows only Ann's town |
| Fetch quest gets a listed instance too | Listed instances and `New` embeds coexist; the listed one runs by itself |
| An inlet links to a trigger and to an audience | Outside trigger links fail the rule (they do not fit the audience); use two inlets |
| A book embeds itself, directly or through another book | Publish error |
| A world trigger inside Fetch quest ("every day at 18:00") | Runs in every copy; conditions do not apply to it |

## What this adds and removes

| Adds | Removes |
| --- | --- |
| `condition`, `BookContext`, `appliesTo`, `BookGone` | Legacy criteria on books |
| `BookInlet`, `BookOutlet`, the `resource.relay` family, one validity predicate | A handler and an extra event hop per book crossing |
| `EmbedBook<V, I, O>`, `InstanceChoice` | A separate catalog type per book, and the catalog invalidation every book edit would cause |
| Per run variables and exported definitions across embeds | |

## Not proven

Nothing compiled or ran. Checked against code: KSP accepts a universal endpoint (`universal_resource_endpoint.kt:19`, compile only); the hard link checks run before `accepts` (`ResourceValueMapper.kt:191-213`); `isReadableAs(_, Resource)` is false (`KspTypeGraphConverter.kt:281`); the engine keys by the full `CompiledResourceKey`, so copies never collide (`CompiledResourceGraph.kt:25-39`).

- **`Book<V>` is not built**; `bind` is built (node 1b), and the `Book` record has no variables yet. Layer 31 waits on 13 ([build-graph.md](build-graph.md)).
- **The id of `I` and `O`.** A derived type's id is the resource whose type has the parameter and the parameter's name (`TypeDefinitionId.derived(embed, "I")`), so `I` and `O` need no field rule however many relay resources their bind reads; what is unproven is a bind that reads relay resources through `book.contents`, and an alias answer for `V`.
- **`book.contents<BookOutlet>()` inside `dynamic()`.** Only `ref.resolve()` and field reads are designed as tracked reads; this is a chain of field reads over pages.
- **`Book<V>` as a reference target** in `Ref<EmbeddedBook.Embed, Book<V>>`.
- **The back link fields on the embed** belong to whichever relation the outside link uses, so the relay family rule must also cover the embed's `inlets` fields. Whether the panel's link drag writes both sides for a relation it learns from a bind.
- **A universal endpoint in a realm test.** Only the KSP fixture exists.
- **Chain through a rewired edge.** Assumed to carry the context like any link, and the values and condition of the authored link.
- **A `Definition` body with `chain`.** `DefinitionScope` is the definition's surroundings and a function's own context parameters are in scope, but no example uses `chain`.
- **Cost of conditions.** Conditions times online protagonists.

## Open

- **Two links into one inlet.** `inlets.started` names the entry and the field it is linked from, not the place in that field's list, so two links from one entry into one inlet cannot be told apart. A kill that goes into a book once for the killer and once for the victim needs this, since the two differ only in their values.
- **A weighted link into an inlet with two targets.** It would become two ways for a random gate, with twice the odds and only one of them picked. Either it stays one way that starts both, or it is a link error like a `One` field.
- A formula field for `Existing.keys`, so "every town that has a market" follows the list.
- The panel's embed node with inlet and outlet slots.
- Repair when an inlet or outlet is renamed or removed while embeds link to it.
