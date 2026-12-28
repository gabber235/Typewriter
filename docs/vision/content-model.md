# Content model

## What it is

How content is shaped and organized. Typewriter content is **configuration through a visual editor**, not visual scripting.

### Pages

The **flexible page system** gives pages different types for different purposes. Each page type is drawn on a **fundamental layout**.

| Fundamental layout | Status | Used for |
| --- | --- | --- |
| Graph | exists | Entries as nodes with links |
| Timeline | exists | Timed content |
| Canvas | future (with resource pack work) | 2D layouts where things are placed |

| Page type | Purpose |
| --- | --- |
| Sequence page | Graphs where starts link to actions (legacy trigger and action graphs). Sequences act upon protagonists and things |
| Scene page | Scenes (formerly cinematics): timed interactions on a timeline |
| Manifest page | Manifest entries: what a protagonist has or sees based on state |
| Static page | Static entries: definitions others reference |
| More later | New page types, each with new entry types |

Planned future page types:

- **Looping scene**: plays in the world, loops, and has no primary protagonist that it blocks. Legacy looping cinematics have this awkwardly; it gets its own page type.
- **Canvas pages**: lay out things on a 2D surface. Examples:
  - an inventory layout
  - drawings or content rendered onto a Minecraft map
  - Minecraft's native dialogs (buttons and custom elements), not Typewriter's dialogue system
  - screens built with resource packs

### Entries

**Entries** are the basic unit of content. Some legacy kinds stay, some get renamed:

| Kind | Meaning |
| --- | --- |
| Start | Begins a chain, such as an event or a calendar moment. No link can lead to it |
| Action | Does things. It says which inputs it needs, and every link into it fills them in. The link and the entry can each have a condition |
| Manifest | What a protagonist has or sees based on state, like legacy audiences. A base kind; audience entries are one subtype |
| Static | Reference based definitions. They never act on their own: any number of static entries changes nothing in the world or for a protagonist |
| Cue, keyframe, scene entries | Timed parts of scenes |
| New kinds | Come with new page types |

### Context and links between entries

A big change: **what an entry needs** becomes explicit. An entry has inputs, each with a name and a type, and every link into it fills them in.

- Legacy triggers implicitly carried a protagonist. That is no longer assumed.
- A start can be about the **world**, with no protagonist. A link behind it can fill in a `protagonist` with a formula, or Continue For Each Member goes on once for each player in a list.
- A link fills in each input with a value or a formula. It reads what the entry before it knows. The same name and type is filled in by itself, and this is also how the protagonist goes along.
- An input whose type may not be empty has to be filled in on every link. A value that only some ways bring is an error, and the fix adds an input where the ways come together.
- Link context and formula context are **the same concept** (see [formulas.md](formulas.md)). Whatever a formula can work with can also flow along links.
- **Extensions decide what their entries give and ask for**, with types of their own (for example a region, or a match for a minigame).

### Organizational units

| Unit | Role |
| --- | --- |
| Book | Top level unit; has instances, edges, conditions, priority |
| Chapter | Groups pages inside a book, like folders |
| Page | Holds entries; has a type |
| Tag | Labels content across books, for search, filters, and selecting content (for example when sending content to a production realm) |

Like entries, they can use **formulas** wherever useful (see [formulas.md](formulas.md)).

### Book instances

- A book has one instance by default, with no variables.
- A book can declare a list of **variables**. Every instance must define all of them.
- During publication, each instance **duplicates all its children**, all the way down.
- Formulas inside the book read the variables of the instance they belong to.
- With one instance, variables act as globals for the book; adding more instances is easy.

Example: a "Bounty board" book with variable `town`, and instances for Riverside and Hilltop.

**Variables are typed fields.** The book declares each variable as a name and a type (picked like any type, including function types). A variable can have a default. The book's variables together form one record type; each instance is a value of that type, so the instance editor shows one real field per variable.

```
Book: Dragon quest
  variables:  town: Town                         reward: context(protagonist: Protagonist) () -> Int
  instances:  riverside  town = Riverside        reward = 50
              hilltop    town = Hilltop          reward = protagonist.level * 10
```

**Where instances come from:**

| Source | Example |
| --- | --- |
| Creator by hand | The book's `instances` field: add `riverside` and `hilltop`, fill in `town` |
| From data | The same `instances` field switched to a formula: `towns.associate({ it.id }, { BountyBoardVariables(town = it) })`, evaluated at publish |
| Using the book | Placing the book in another book as an entry. The creator chooses a new instance for that use, which shows every variable, or one, several or all of the listed instances |

An instance is identified by the book and its key; renaming an instance key moves its stored data along (through a migration at publication).

The book author declares the types; every instance's value and formula must fit them.

Using `reward` inside the book:

```
amount = book.reward                 protagonist in context: passed implicitly
amount = book.reward(protagonist)         same, explicit
no protagonist: book.reward          error, which protagonist?
club.members.map { book.reward(it) } ok, one for each member
```

**Stored data is per instance automatically.** A book instance is an identity (see [data-storage.md](data-storage.md)), so progress in the Riverside bounty board is separate from Hilltop.

### Links between books

- Entries can link to each other across pages within a book.
- By default, entries **cannot** link across books.
- To connect books, a book declares typed **incoming edges** and **outgoing edges**. They are black boxes wired to something else:
  - An incoming edge says "I am triggered by something of this type".
  - An outgoing edge says "I trigger something of this type".
- One entry places a book inside another book. It gets its fields from the edges and variables of that book, live while editing:
  - Outgoing edges become fields on that entry.
  - The incoming edge decides what can trigger it.
  - The entry says which instances it is for: a new one, one or more of the listed ones, or all of them.
- The entry can expose undefined book variables as fields to fill in, like any entry.

A book can be placed in the books that import it (see [formulas.md](formulas.md)).

This makes a set of entries reusable as **one new entry type**, similar to a function, built inside Typewriter without code. A use can create its own book instance, or share the listed ones.

### Conditional books

A book can be applied to a protagonist conditionally, through a boolean formula (what replaces legacy criteria). Example: a book applies only when a formula holds **and** the protagonist has the book's resource pack loaded (see [resource-packs.md](resource-packs.md)).

```
Book: Dragon quest
  condition: protagonist.level >= 10 && protagonist.has_resource_pack(dragon_pack)

Ann (level 12, pack loaded)  -> applies
Bo  (level 4)                -> does not apply
```

**When a book does not apply, its content acts as if it does not exist** for that protagonist:

| Content | For Bo |
| --- | --- |
| Triggers (click the smith NPC) | Do not fire |
| Manifest entries (visible NPC, quest in sidebar) | Not shown |
| Rule control (deny breaking blocks in a region) | Does not apply to him |
| Stored data (his progress) | Kept, unused |

- **The condition turns false mid interaction:** the running interaction from that book **stops right away**.
- **Each player is asked on their own.** Example: Ann (applies) and Bo (does not) enter the dragon cave together, and a chain goes on for each of them. The cutscene plays for Ann, and Bo sees nothing. In a cutscene that they share, Bo is not in it either.
- **Content without a protagonist** (a world trigger such as "every day at 18:00") **always runs**; the condition does not apply to it.
- **Per instance:** the condition can use book variables, so each instance applies to different protagonists: `protagonist.town == book.town`.
- **Books only.** Chapters and pages have no conditions. The book is the boundary: nothing outside it can reach in except through edges, so a protagonist outside the book simply never triggers its content. Inside a book, pages reference each other freely, so a page condition would make no sense.

### One player, several, or none

A chain is not about a player by itself. An event gives what it knows, such as a `killer` and a `victim`, and each link says for whom the next entry runs. A calendar moment has nobody.

- **Something that lasts** (a party, a team, a guild) is a variable with its own data (see [data-storage.md](data-storage.md)). It is not a special kind of group.
- **Whoever it is about right now** (everyone in a region, every member of a party) is a list of players. Continue For Each Member goes on once for each.
- **Playing one dialogue or scene together** is wanted. Who joins the party halfway comes in, a lost connection does not stop the others, and a formula says who decides that it goes on. How it works is [open](../design/interactions.md#several-players-in-one-interaction).

## Who it serves

Content creators (reuse, composition), marketplace sellers (sellable, tweakable books), protagonists (personalized and shared experiences).

## Why

Reuse and composition without code: books behave like functions with parameters, and instances let one design serve many places.

## Horizon and maturity

| Item | Horizon | Maturity |
| --- | --- | --- |
| Graph and timeline layouts; sequence, scene, manifest, static pages | closed beta | shaped |
| Inputs on entries, values and conditions on links, starts without a protagonist | closed beta | settled |
| Link context is the same concept as formula context | closed beta | shaped |
| Extensions decide what their entries give and ask for | closed beta | shaped |
| Looping scene page | later | sketch |
| Canvas layout and canvas pages (with resource packs) | later | sketch |
| Manifest entries | closed beta | shaped |
| Formulas on organizational units | closed beta | shaped |
| Book instances and variables | closed beta | shaped |
| Edges between books, generated entry types | closed beta | shaped |
| Conditional books | closed beta | shaped (work started) |
| Non applying content acts as absent; running interactions stop | closed beta | shaped |
| Conditions per instance using book variables | closed beta | shaped |
| A shared interaction with a player the book does not apply to | closed beta | sketch |
| Conditions only on books, not chapters or pages | closed beta | settled |
| Links say for whom an entry runs | closed beta | settled |
| Playing one interaction together | closed beta | sketch |

## Open questions

- None yet.

