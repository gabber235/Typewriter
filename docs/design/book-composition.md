# Books: imports, and a book you use many times

How one book uses another. A book **imports** another one to name what is in it. A book that is built to be repeated, such as a gate, is a **reusable book**, and each place that needs one has a **use** of it: one entry with its own values. Accepted 2026-12-28. It replaces book variables, instances, `EmbedBook` and the relays of the older design, which are not to be built.

Built and in V1: the condition of one book, see [Conditions](#conditions), and [imports](#imports), except what [Part 1 in pieces](#part-1-in-pieces) lists as not built. Everything else here is designed and not built. The [order of work](#order-of-work) has four parts.

The need behind it: a small part that is repeated a lot, like a function. Twelve gates, a few entries each, often spread over several pages, with their own place, blocks and state. Both "only details differ" and "this one has something extra" have to be easy.

## End to end

The book **Gate** is reusable. **City** imports it and has twelve gates. Gate 7 also has a guard who speaks when it opens.

```
Book Gate (reusable), imports Economy
  sequence page   inlet  open_it   leads to open_gate
                  lever_pulled (event)  ->  open_gate      values: protagonist = event.protagonist, price = 5
                  open_gate             inputs: protagonist: Protagonist, price: Int
                                        condition: !open && coins >= price
                                        changes: open = true, coins -= price
                                        ->  outlet opened   values: protagonist = protagonist
                  outlet opened         gives: protagonist: Protagonist
  manifest page   inlet  who_sees_it   leads to closed_blocks
  static page     place, lever   Definition, must be filled in per use
                  blocks         Definition, optional per use, starts as oak_fence
                  open           Variable without keys, shown to others

Book City, imports Gate
  Gates (manifest page)   north_gate: Use Book Gate   place = (100, 64, 20), lever = (98, 65, 20)
                          gate_7:     Use Book Gate   place = (40, 70, 12), lever = (38, 71, 12)
                                                      When opened -> guard_speaks, protagonist = protagonist
  Story (sequence page)   button_pressed (event) -> gate_7, inlet open_it   values: protagonist = event.protagonist, price = 0
                          guard_speaks: "Halt! Who goes there?"
```

1. Ann clicks the button. The link leads to `gate_7` through `open_it`, so to the `open_gate` of gate 7, and fills in its `protagonist` and `price`.
2. `open_gate` reads the `open` of gate 7 and Ann's `coins`. It makes gate 7 open. The other eleven stay as they are.
3. Its link into the outlet `opened` gives Ann. What `gate_7` has under When opened starts, so the guard speaks. For `north_gate` nothing is linked there and the chain ends.

## Imports

A book can use nothing of another book unless it imports that book. This is strict and covers every use: a name in a formula, a link, a type, a key, and any field that selects a resource, with the pickers and the search that offer one. It keeps the check of a book small, tells which books a server needs together, and keeps connections easy to follow.

- An import names **a book or a tag**. A tag brings in every book that has it, or that has a tag below it. An exclude of a tag works the same way.
- Books and tags can also be **excluded**. An exclude always wins.
- Imports **do not pass on**. When Dragon imports Party, and Party imports Guild, Dragon still imports Guild itself to use `club.guild.bank`.
- Two books **may import each other**, each with an import of its own.
- A **configuration set** is in no book, so it has its own list, with the same rules. A set that only holds the overrides of one page, entry or book is part of that book, so it uses the list of that book and sees its names.
- When two imported books bring the same name, the book gives one of the imports a short name.
- Importing is not using. Importing Economy gives a book the one `coins` there is. Only a [use](#a-use) makes another gate. A book that imports or excludes a book that an engine leaves out still runs there, as long as it uses nothing of it.
- Deleting a book or a tag takes its line out of every list, short name included. A place that really used something of the book shows its own error.
- An ordinary book shows everything it has to the books that import it. A [reusable book](#a-reusable-book) shows only what it chooses.

What an import has to give, from [node 11](build-graph.md#node-11) and [overrides](overrides.md#other-books):

- Variables in full: read, change, follow and override them.
- A Variable with fields as a type, under whatever short name the import has.
- The dot form, such as `victim.coins` for a `coins` of an imported book.
- Entries as keys, such as an NPC of another book.
- One value for all: importing a book never makes a second `coins`.
- What a server misses. A server gets only the books it selects, and never another book by itself. When a selected book needs one that the server does not have, that is an error that names both. This also holds for a book that the importer cannot name, such as Guild through Party.
- Removing an import, or moving an entry to another book, shows everything that breaks.
- Which books import this one, as a quick question in the editor and on a server.

A player's or operator's own command, such as `/tw fire`, is in no book, so it needs no import.

## A reusable book

Reusable is a setting of a book. A reusable book never runs by itself: it runs once for each use.

- It chooses which of its [Definitions](formula-language.md#definition) **each use fills in**, and for each whether it **must be filled in** or is **optional**. For an optional one the value of the Definition is the default. For one that must be filled in, the value is only an example to look at while editing, so the place of the first gate never becomes the place of the other eleven by accident.
- It chooses which Variables and Definitions **others see**. A Variable that is shown can be read, changed, followed and overridden. A Definition can be read.
- **Everything else is hidden** from other books, also from search. So it can be rebuilt without breaking a use.

Inside, nothing changes. Formulas read `place` and `open` by name, as in any book.

What differs per use, and where it goes:

| What differs | Where |
| --- | --- |
| Always the same for one gate | A Definition that the use fills in, with a value or a formula |
| Per player | The same, with a formula that takes the player |
| Each time it starts | An input of what is behind an inlet. The link fills it in |
| What happens next | An outlet |
| A schedule, an interval, a server | A Definition too. Those fields take no formula in V1 and become a `Var` in `PublishScope` |

A Variable to watch or change cannot be filled in on a use. The Variable Event or Override stays in the book that knows the Variable, and links to an inlet.

## A use

`Use Book` is one entry. Its first field picks the book. Its other fields follow from that book through [`bind`](formula-language.md#bind): one for each Definition to fill in, and one for each outlet.

- **It can stand on a page when its book has an inlet or an outlet on that kind of page.** That includes page types of extensions. Never on a static page, since entries there do nothing by themselves.
- **It has one home page.** Another page where a link touches it shows the same entry, not a copy, and it can be edited there. Moving it to another page that fits keeps its links and what it saved.
- **It is a value.** The book is also a type, as a Variable with fields [is](stored-data.md#one-value-or-the-thing). `north_gate` is one `Gate`, so it can be an input, a key or a Definition.

| You want | You write or choose |
| --- | --- |
| Know if it is open | `north_gate.open` |
| Count the open ones | `Gate.all.count { it.open }` |
| Hold it open for a while | An Override on `Gate.open`, For `gate = north_gate`. Left empty it is for every gate |
| React to any gate | A Variable Event on `Gate.open`, which gives `gate` |

- **The type belongs to the book**, never to one use. Tried: when each use worked out a type of its own, a list of two gates had no type.
- **`Gate.all`** holds the gates of this book and of the books it imports. A gate inside a castle is not among them.
- **What it saves** belongs to the use, by ids and never by names, so renaming or moving a use loses nothing. Deleting the use ends its data.

## Inlets and outlets

Points on a page where the outside connects. They are **not entries**: they have no handler, and nothing runs an inlet. The book owns them, each with the page it is on and its place there, because a page type says itself which entries it holds and an extension writes its own. Deleting the page deletes them.

### An inlet forwards

An inlet has a **name** and one thing it **leads to**. A link into the inlet of a use is a link to that thing in that copy: the same types fit, it asks for the same inputs, and it gives the same errors.

- **The inlet keeps ids of its own for the inputs**, and knows which input of the entry behind it each one stands for. A link from outside stores the ids of the inlet. Rename an input, and nothing happens. Lead the inlet to another action, and inputs with the same name and type take over the values, in every use. This also has to hold for a book that somebody else made and updates, where nobody can edit the links into it. Without ids of its own, those links lose their values.
- **An input that is left over or missing** gives the same error or warning as on a link to an ordinary action.
- **It can lead to an inlet of a use** inside the book, so a castle can pass on the `open_it` of its gate. A circle of inlets is an error.
- **Nothing linked to it** changes nothing. What is behind it works as if the inlet were not there, so without an audience everyone sees the blocks.
- **An audience linked to it** reaches only what is behind that inlet, not the rest of the gate.
- **Two links into one inlet** are two links, each with its own condition and values.

A link stores the use and the inlet: `Ref(target = gate_7, inlet = open_it)`. Both count for equality, and both are indexed. Such a link never stores a back link in the shared book.

### An outlet hands over

Behind an outlet every use goes on in its own way, so an outlet is not the mirror of an inlet. It says **what it gives**, and each use gets one field for it.

- **On a sequence page** it gives inputs, which the links into it fill in as for an action. A new outlet starts with `protagonist`. The use gets a list of links, such as When opened, and their formulas read what the outlet gives.
- **On other pages** the first thing connected to it decides which kind of link it is for. The use gets the field that link has: a list of audiences or what hangs under them, or exactly one region.
- **Required and empty** blocks publishing, as for any required field.
- **It stays a step when the game runs**, on a sequence page only. A [random gate](events-and-handlers.md#changes-and-complete) inside the book picks the link to the outlet once, and then everything linked behind it runs. Replacing the outlet by the links behind it would change those odds. It also keeps a refused link in the book, so an outlet without links does not bring back the message for the player.

### Nothing leaks through the border

- Behind an inlet only its inputs are known, never what the caller had. When an inlet and another link inside the book lead to one entry, what only the other link brings may be missing there, as for any [two ways that come together](events-and-handlers.md#inputs-and-values).
- Behind an outlet only what it gives is known.
- So whether a book has errors never depends on who uses it.

## A book in a book

A Castle is a reusable book with a use of Gate inside. Three castles are three uses, and each has its own gate, open or closed.

- The fields of the inner use can read what the castle is given: `place = corner + (5, 0, 0)`.
- Others see only what Castle shows, not its gate.
- A book cannot use itself, also not through another book. Importing each other stays fine.

## Making one, and changing it

**From a selection.** Select the entries of the first gate, on as many pages as needed, and choose Turn into a reusable book. A preview lists everything that crosses the edge of the selection and what it becomes:

| Crosses the edge | Becomes |
| --- | --- |
| A Definition that only the gate reads | Filled in per use. The first gate keeps its values |
| A Variable that others read as well | Shown. The scoreboard now reads `north_gate.open` |
| A link that comes in | An inlet |
| A link that goes out | An outlet |
| `coins` of Economy | Stays shared. The new book imports Economy |

The entries move to the new book. One use takes their place and keeps what was saved.

**Twelve.** Duplicate the use, or edit all uses in a table. The table is a view of the same entries.

**Changing the book** changes every use. Before a field is removed, or one that must be filled in is added, the editor shows which uses need a look. Renaming is always safe. **View as** shows the book with the values of one use.

**Deleting** a use also removes the links to it. Deleting an inlet leaves the links to it as errors, so they can be repaired.

## Publishing

Each use makes a copy of every resource of its book. A copy is its own entry, so handlers, `Candidate<E>`, links and stored data need no special code.

```
CompiledResourceKey(source = open_gate, context = ["gate_7"])
CompiledResourceKey(source = open_gate, context = ["front_castle", "front_gate"])   // a gate in a castle
```

The path holds the ids of the uses, shown here by name.

- **Copies are thin.** The stored entry is the same for all copies, so it is stored and decoded once. A copy adds its path, what the use fills in, and where its links lead.
- **Links come from the published edges**, never from the stored `Ref`, which cannot name a copy. A link into an inlet is published as an edge to the entry behind it, with the path of the use added. A link into an outlet leads back out, to the use.
- **What is saved gets the path as a hidden key**, under the id of the book. `Gate.open` stays one declaration, and deleting a use clears its rows.
- **A Definition** differs per copy when a use fills it in, or when it reads one that does.
- **Shared configuration sets** stay shared. A set applies to a copy through the books on its path, and `inherited` resumes below the current contribution. Two uses of one book never share an answer that reads their own values.

## Conditions

The event core builds conditions over one book (decided 2026-11-22, built in the live content slice): `Book.condition`, `BookContext` (`protagonist`, `engine`), and applies-to over the element's one book, in `Candidate` and `fire`. A book is a compilation unit, so it publishes as its own shard and an engine reads a published entry's book condition from the publication. A book's condition is the engine graph query `BookApplies(book, protagonist)`, read through the same value read as entry values, and kept for every held protagonist (`HeldBookConditions`). A book with no condition applies to everyone. It fails closed: a condition that fails to evaluate, or a book missing from the publication, applies to nobody. A read with no answer yet is no failure; it fails the query until the input arrives and reruns it. A session subject is asked about its protagonist; an engine subject, or none, gets every entry. Paths through uses, below, are not built and come with Use Book.

An element applies to a protagonist when every book on its instance path applies: an action of Fetch used by City as `iron_quest` needs the conditions of both City and Fetch. Each copy knows its books, set at publish.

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

## Stopping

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
- `whole`: the book the interaction started in no longer applies, so the whole interaction ends with its identity. Otherwise only the step from the used book ends, and its links do not fire.
- When several players share the interaction, the one the book stops applying to leaves it, and the others go on ([interactions.md](interactions.md#several-players-in-one-interaction)). How that is built is part of the new design.

## Not proven

Tried on the code of node 11 in throwaway experiments, which are removed again:

- A use takes its fields from another book with the right types, and `north_gate.width` reads, adds up and counts. A typing error and a hidden name are both errors.
- A link into an inlet asks for the inputs of the action behind it, also through a second inlet. Renaming an input or changing its type inside reaches the link outside. What only the caller knows is unknown inside.
- After an inlet led to another action, links with ids of the inlet kept their values, and links with ids of the action had an error. The ids were matched by hand.
- Two copies ran at once. Each kept its own inputs through the outlet and followed its own links, and one pick inside the book ran both links behind the outlet. The copies and their edges were made by hand.

What the last one needed, and is not there yet: following links from published edges (`Triggerable.kt`), stored entries that every copy shares (`ExecutionRecords.kt` keeps only the root ones), and formulas of a copy that are checked by their entry (`PublishedOutputs.kt`).

Not tried:

- **Own state per use.** The declaration of a Variable drops the path today, so all copies would share one `open`. This is the largest piece of engine work.
- **Inlets and outlets on manifest and extension pages**, and drawing points on a page type that an extension wrote.
- **Publishing** real copies, and hot publish while they run.
- **The editor:** showing an entry on another page, the table, and turning a selection into a book.
- **Size and speed** with many uses. The older estimate for 200 entries in 50 copies is about 20 MB as full copies and about 2 MB thin.
- **Cost of conditions.** Conditions times online protagonists.

## Open

- A use on the timeline of a scene needs a time as well. It waits for [scenes](scenes.md).
- Something that is made while playing, such as a dungeon for each party, is not covered. Much of it works with a Variable that has the party as its key.

## Order of work

Each part is usable by itself.

| Part | Node | What a creator can do after it |
| --- | --- | --- |
| 1. Imports | 13 | Import and exclude books and tags. Without an import nothing connects |
| 2. Use Book | 31a | Place twelve gates by hand, each with its own values, state, inlets and outlets |
| 3. Quick to make | 31p | Turn a selection into a book, edit uses in a table, View as, see a use from other pages |
| 4. All gates at once | 31c | `Gate.all`, and one Override or Variable Event for every gate |

[Stopping](#stopping) is node 31b and waits for the new design of interactions.

### Part 1 in pieces

Agreed 2026-12-28.

1. **The list.** Imports and excludes on a book and on a configuration set, with short names. One place in the realm answers which books a book sees and which books see it, and follows a change of a tag. Everything below asks that place. **Built:** `Imports` on every `Importer`, asked through `ImportedBooks` and `ImportersOf`.
2. **Names.** Formulas and suggestions find what imported books have: names, types and the dot form. The same name twice is an error that writes out both choices. **Built**, see [Imports in formulas](formula-language.md#imports). The dot form finds the variables of imported books too: `victim.coins`, or `party.coins(victim)` when two books have `coins`.
3. **Links and fields.** A link or a field to a book that is not imported is an error that offers the import. Pickers only offer what fits. Removing an import or moving an entry shows what breaks, which follows from this check. **Built:** the finding `book_not_imported` names the book and points at the list of imports to change. A link stored at both ends needs an import on one side only. The pickers of a link field and of Link with leave out what is not imported. The search over the whole realm still finds every book, since it is for going somewhere and not for using something. The type picker only knows types from code, so it has no custom type to leave out.
4. **Servers.** A server gets only the books it selects. When one of them needs a book that the server does not have, that is an error, and nothing is added by itself. **Not built:** V1 sends every book to every server, so the error can only appear once a server [selects its books](node-10.md). An engine that leaves out a book for another reason already leaves out the books that link to it, and names both.
