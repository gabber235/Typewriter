# Collections in authoring

A collection is a set of typed rows, each with a stable key. Browsing tags, picking a parent tag and searching everything are three ways to use the same rows. Search is an option on a collection. It is not the thing the others are built on.

Extend the existing `CollectionSource<Row, Key>` (`PresentationBuilders.kt`). It adds no runtime primitive, replication service or query language for extensions.

## Decided

- **One change, not slices.** The rewrite replaces every search path together, after [stored data](stored-data.md) (merged in #630) and [configurations](configurations.md) (#629). This is an agreed exception to the slice rule in `AGENTS.md`.
- **Continuous scrolling.** No pages and no page buttons.
- **No fixed buttons per kind of data.** A realm can declare hundreds of stored values, so kinds are found by typing.
- **General before specific.** The examples below test the model. None of them gets its own mechanism.
- **Filtering runs where the data is complete.** That is usually the realm. See [Where a read runs](#where-a-read-runs).

## The four parts

| Part | What it says | Who owns it |
| --- | --- | --- |
| **Source** | Which rows exist, their key, whether each can be chosen, and how they relate | The extension that owns the data |
| **View** | Which rows to read: restriction, order, search text, visible range | The place that shows them |
| **Presentation** | What one row looks like | The row's type, chosen by role |
| **Consumer** | What choosing a row means: write a value, open it, or nothing | The field, browser or command |

Sources and presentations are declared once. A view is cheap and made where it is used.

## What an extension author writes

Blocks marked **today** compile now. Blocks marked **proposed** settle the shape. Their exact names are open.

### Resources: tags

**Today** the library declares its tags once in `LibraryInspectorLayouts.kt`:

```kotlin
internal fun libraryTagCollectionSource(): CollectionSource<TagCollectionRow, ResourceId> =
    coreTagCollectionProjection().projectedCollectionSource {
        selectability(expressions.selectable.orElse(literal(false)))
        relations("parents", expressions.parents.map { target }.orElse(emptyListExpression()))
    }
```

The book inspector already picks from it, and the inheritance graph draws it:

```kotlin
val tagOptions = libraryTagCollectionSource()

tags { collectionInput { items { linkInput(source = tagOptions) } } }
tagInheritanceSection("effective-tags", "Effective Tags", tagOptions, expressions.tags.map { target })
```

Keep this API. `linkInput`, `collectionLookup`, `collectionGraph` and `sources.collection` stay the consumers of a source, and gain views. Do not add a second way to pick beside them.

**Proposed:** a source is a named property of an `Authoring` object, like rules and presentations, and can be restricted and ordered where it is used.

```kotlin
object LibraryCollections : Authoring {
    val tags = coreTagCollectionProjection().projectedCollectionSource { /* as above */ }
}

// Only root tags, by name.
linkInput(
    source = LibraryCollections.tags
        .where { row.parents.size eq literal(0) }
        .orderBy(TagCollectionRowFields.name),
)
```

- The field decides the link type. A book field stores a `Ref<BookTags.Book, Tag>` and a parent field stores a `Ref<TagParents.Child, Tag>`. The compiler rejects a source of another resource type.
- The relation decides whether a link is legal. A parent picker leaves out the tag itself and any tag that would close a cycle, also through an unsaved edit. The realm checks again on save.
- Row looks come from the presentation roles that exist (`ITEM`, `REFERENCE_PICKER_RESULT`, `RESOURCE_SEARCH_RESULT`). An extension needs no Flutter widget.
- A plain resource needs no row type. Declare a projection only when the rows hold something the resource does not.

### Values: icons and domains

A value that is not a resource never gets a made up resource ID. **Proposed:** the value is its own key.

```kotlin
val suggestedIcons = valueCollection("mdi:home", "mdi:account", "mdi:star")
```

The icon field merges three sources: suggestions, recent choices and the Iconify HTTP search.

- Typing `home` shows `mdi:home` at once, while Iconify is still answering. A timeout is shown on the Iconify group only.
- The field shows the saved icon from its own value, also when no source lists it any more.
- The two character minimum, delay, cache and history belong to the HTTP source, as `gate`, `debounce`, `cache` and `history` do today.

A value that servers report works the same way, and is built. An extension declares `MythicSkill`, writes a `ServerReport` with the skill names from a `Reporter`, and registers it with `reported(...)` ([domains.md](domains.md)). The realm gives one row per name, with what each server says about it. The picker, formula completion and the check read those same reports.

### Stored data: every player

This is the case the model must allow. The player data screen itself is separate work.

**Proposed:**

```kotlin
// One row per known protagonist, with their coins when they have any.
val balances = protagonists.collection {
    value("coins") { stored(CoinsDefinition, protagonist = key) }
}

list(balances.orderBy { value("coins") }.descending())
```

- **Start from the people, then join their values.** Starting from stored values hides everyone without one. A prototype over 10,000 made up protagonists lost 2,000 of them this way.
- A row separates a stored value, a default, a pending answer and no access.
- A value with two owners, such as a debt between two protagonists, is one row with both roles in its key. It is not two rows.
- Watching stored values from the browser is not built, so this view refreshes on demand. Node 9b built `WatchView` for live values, not for lists of stored values. Authored rows update live from the first version.

### Computed rows: the configuration inspector

The configuration part of an inspector lists one row per field, with its value and where that comes from. It has no search text and nothing to pick. Its key is the subject, the configuration use and the field, so pinning a value changes the row's source and keeps the focus on it.

**Decided:** the inspector keeps its own small read, `InspectResource`, and its own rows. Each edit asks again, and the complete answer replaces the one before. It has no search session, and it does not use the list component of search. It only follows the same rule: a row keeps its key, and focus stays with the row.

- **Stable keys.** A section has the part and type that contribute it as its key, and a field has its path in that section. Each button in a row has a fixed identity too. A value that is pinned or changes source keeps its row.
- **Focus stays while waiting.** The panel shows the last answer until a newer one arrives. The buttons that change a value do nothing meanwhile, but keep the focus. When the answer fails, they stay off until a retry and do not keep it.
- **Focus never drops when a button goes.** When a new source takes away the focused button or link, focus moves to the edit button of the same row. A row that cannot be edited has no such button.

`inspector_focus_test.dart` proves this for pinning and resetting a value, for editing it, for a source link or source list that goes away, and for a section that moves while the answer is awaited.

## Identity

| Rows | Key |
| --- | --- |
| Resources | Resource ID |
| Distinct values | The value |
| A list that can repeat values | The owning list and the item ID |
| A map or graph table | Its key |
| Stored values | The complete place: declaration, owners by role, path |
| Inspector fields | Subject, use, field |
| Groups | The group definition and its key |

- **Restricting, ordering and mapping one row to one row keep keys.** Flattening, joining and grouping must state their new key. A duplicate key is an error, never a silent overwrite.
- **Carry the key with the row everywhere.** A search over a published collection receives the key and the resource of each row from the realm, and its result mapping reads both the row and the key.
- **The key, the saved value and the shown text are separate.** Two sound cues can play one sound. Picking a cue to save its sound must not make the field depend on that cue. When the saved value is not the key, the picker states how to show it.
- **Equal text does not mean equal things.** Merge two sources only when one owner defines what counts as the same. Otherwise show two groups.
- **A saved value stays put.** Text, filters, scrolling or a source going away never change it. A field shows it as loading, present, not allowed here, or unavailable.

## Where a read runs

Run the whole decision of which rows match, and in what order, in one place that has all the rows.

| Rows | Runs in |
| --- | --- |
| A complete, small set the panel already holds | Panel |
| Resources, stored values, anything large, private or with extension logic | Realm |
| Live mirrors | Panel engine |
| An outside HTTP search | Its provider |

Fifty rows on screen are not a complete set. Filtering them again gives a wrong answer that looks right.

1. **Check access** and the working observation. A field the reader may not see cannot be used to filter or sort either, since the result would reveal it.
2. **Restrict, search and order** over all rows. Break ties by key.
3. **Take the visible range**, plus a bounded margin for scrolling.
4. **Compute display fields** for those rows only.
5. **Check again when a row is chosen.**

Unsaved edits count. Read the saved state with the working edits on top, and drop saved rows the edits replaced or removed before ordering.

Use [query graph](query-graph.md) tables and indexes for data that lasts. Never make a graph result per search text. In a prototype, 50 search texts over 1,000 people made 50,000 computations.

Expressions that run in both Kotlin and Dart need one shared set of test cases. Other extension logic runs only where its owner runs.

## Searching authored resources

**Built for global search, link fields, operation candidates such as Move to, and [published collections](#searching-a-published-collection).** The panel asks the realm with `ReadCollection` (`collection.skir`), which replaced `SearchAuthoring`. The realm answers from memory, with the panel's unsaved edits applied, and gives one range of row keys and the total. The panel shows each row from its own working document.

| Part | State |
| --- | --- |
| Search, ranking, restrictions and unsaved edits over all resources | Built |
| Search over projected rows, such as tags | Built, see [below](#searching-a-published-collection) |
| Scrolling through ranges in the panel | Built, see [what the creator sees](#what-the-creator-sees) |
| Asking for another order than relevance | Built inside the realm. `ReadCollection` has no field for it yet |
| Asking about [rows by ID](#asking-about-rows-by-id) | Built for all four authored sources. A fifth source holds the values servers report, such as items and worlds. Its rows are no resources, so it refuses `among` and takes `only` |
| A [refusal of its own](#when-access-is-refused) for lost access | Built for both ways of asking the realm |
| Time and memory on a large realm | [Measured](#measured-cost) up to 8,000 made up notes |
| Search text and indexes in the database | Removed. The database stores the resources and their links only |

The realm keeps **prepared text** in memory for every authored resource: its name and its searchable content, ready to compare. The name is the label from the resource's declared display. The content is the resource ID and the text, map keys and enum cases at any depth.

- **One copy for all readers.** The prepared text belongs to one saved authoring view and is replaced together with it. A search never sees text that is newer or older than the resources. A reader that still holds an older view keeps the text of that view.
- **Made on first use.** Starting the realm or committing prepares nothing. The first search reads every resource. The first search after commits prepares only what they changed and shares the rest. A new catalog generation starts over, since displays can change.
- **Unsaved edits stay private.** A search with working edits prepares only the edited resources, uses them instead of the shared text, and leaves out removed ones. That text ends with the read and never enters the shared copy. Edits based on an older saved view are refused as stale. The panel then refreshes its saved state and asks once more.
- **Some names depend on other resources.** A resource can use a type that another resource declares, so its label can change when that other resource does. Each view, also one with unsaved edits, reads those names again. Their content and all other names stay shared.
- **Some labels exist only in the panel.** A label that falls back to the name of the type needs the panel to evaluate it. The realm has no name for such a resource, so a search finds it by its content only.
- **Never stored and never a query graph result.** It is made again from the resources after a restart.

### Ranking

A resource matches when every word of the search is found in its name or content. A word may be any part of a text, as in Move to, so `hom` finds `home`. Resource IDs are content too, so a very short word can match many resources in the last rank. Its rank is the first line that fits:

1. The name equals the search text.
2. The name starts with the search text.
3. Every word is in the name.
4. At least one word is only in the content.

Case never matters, and does not depend on the language of the machine. Equal ranks follow the name, then the key of the row, which is the resource ID in global search. The same data always gives the same order. A resource without a name comes last in its rank.

**An order the view states wins.** The search text then only decides which rows stay, and the rows follow that order. Relevance is the order when the view states none. Without search text and without an order, rows follow their key.

Ranking or ordering runs over every match before the range is taken. How often a word occurs does not count.

### Searching a published collection

A search input over a collection that a presentation publishes, such as tags, asks the realm in the same way. The panel names the presentation, its role, its subject and the source ID. The realm looks the collection up in its own catalog, so nobody can send a projection of their own.

- **Typed text always searches as global search does.** It uses the name and content of the resource behind the row, with the same ranks. Without text, rows follow their key.
- **`where` only restricts.** It can read the row, the resource, the typed text, the selectors and the values around the input. It never changes the order.
- **`.rank` and `.cache` are refused** when a search over a published collection is declared. The realm ranks all rows, and an unsaved edit can change any answer.
- **Selectability and `where` run first,** before the search, the total and the range. A row that cannot be chosen is never counted.
- **Only a published `where` runs.** The realm accepts one that this presentation publishes for this collection, together with exactly the inputs it reads. It always fills in the row and the resource itself.
- **Authored inputs travel as locations.** The realm reads them with the unsaved edits applied. The typed text, selectors and other values without a location travel as values.
- **A choice is checked again when it is made,** also one from the recent choices. The panel asks the realm [by ID](#asking-about-rows-by-id) whether the row still belongs, with the current edits. A row that is gone, writes another value now or cannot be confirmed is refused with the reason. A value that is already chosen can always be kept or removed.
- **An omitted field follows its declared default** in the row, on the realm and in the panel. An explicit null or unfilled value stays as it is.
- **Some operations exist only in the panel,** such as `resource.*` and `number.format`. A `where` that uses one is refused with the reason.

Every range evaluates all rows of the collection again. That cost is not measured yet.

### Asking about rows by ID

A read can carry `among`: the exact IDs of the resources it asks about. All four authored sources take it: all resources, link targets, operation candidates and published collections.

- **Left out means no restriction.** An empty list means no rows at all. The two never mean the same.
- **At most 200 IDs** in one read. More are refused.
- **Exact IDs only.** It does not add what those resources own, unlike the ownership filter.
- **It only restricts.** Selectability, `where`, the type and ownership filters and the search text still apply. The total counts the rows that remain, and they are ranked before the range is taken.

The panel uses it for three things:

- **Rows that moved.** When a shown row is not in the ranges read again, the panel asks whether it left the result or only moved.
- **Rows to keep.** Once the creator asks for the new order, the panel finds the range that a focused or selected row moved to. It compares positions by ID and halves the ranges that are left, so this takes a few reads.
- **Choices.** A link target, and a row of a published collection, is asked about once more before it is written.

### Access

Today every member of the organization may search every resource of its realm, so one shared copy is safe. Restrictions by type, owner and target apply before ranking and before counting, so a total reveals nothing either. When access becomes narrower than the realm, text a reader may not see must be left out **before** matching. Joined text cannot tell fields apart, so access per field also needs the prepared text split.

#### When access is refused

Both ways of asking the realm answer a refusal with `permission_denied_error`: a read that gives one range (`ReadCollection`) and a search that sends rows as it finds them (`WatchRealmPresentationSearch`). The panel treats a refusal by the message broker or by an HTTP source the same way.

- **A refusal takes the rows away.** The panel drops every row of that source, also those in its caches and recent choices. Rows of other sources stay.
- **Any other failure keeps them.** After a timeout or a lost connection, rows that still belong to the current state stay on screen beside the error.
- **Who can refuse.** Code of an extension can refuse the candidates of an operation and a search it declares. The other three sources of `ReadCollection` have no check of their own, so there only the broker refuses.

### Other collections choose their own storage

Prepared text is how the resource source answers a view. Nothing outside that source may depend on it. Stored values can outgrow memory and may use the database, and an outside search uses its provider. All of them keep the same contract: key, restriction, order and range. Resources can move to another storage later without a change for pickers or lists.

### Measured cost

`cargo xtask check realm-scale` searches a realm that saves in memory, with 8,000 made up notes that have realistic titles and nested text. The words are in 7,638 of them, so nearly every note is ranked. Times are from one development machine and are printed, not gated.

| Search over 8,000 notes | Time |
| --- | --- |
| The first one, which prepares every note | 94.440 ms |
| The same words again, median of 9 | 8.135 ms |
| The first one after a commit that changed one note | 9.439 ms |
| Eight readers at once, each with an unsaved edit, medians | 19 to 25 ms |

- **Memory:** the prepared text keeps 5,244,944 bytes of heap for 2,480,977 characters. Besides its characters, a note costs 339 bytes, and the check fails above 400.
- **Whole process:** the run stayed under a limit of 8 GiB without swap. Its peak of 5,532,057,600 bytes includes the other scale tests, so it is no figure for search alone.
- **Checked, not only timed:** every search gives the range, order and total of a full scan. A search prepares only its own unsaved edits, and a commit only the note it changed.

Keep a large search fixture in `realm-scale`, on a realm that saves in memory, and under a memory limit for the whole process. An earlier ad hoc fixture of 10,000 resources in the database used 34 GB of native memory, which a heap limit does not stop.

## What the creator sees

- **Global search** keeps separate groups for commands, resources and other contributions. It is as tall as its results need. Opening a group continues the same search as a full list.
- **A picker field** opens in place and shows its saved value when closed.
- **Lists scroll without end.** The panel asks for ranges, by position where the source can, otherwise from a known row. Far away rows are dropped. An unknown total is shown as unknown.
- **Focus stays on the same row** when rows move, arrive or leave. A new result never selects or opens itself.
- **Values update in place, order waits.** While someone browses, a change in order shows a notice. A ranking that must stay live can opt into moving at once.
- **Lost access is immediate.** Rows, previews and caches are cleared.
- Loading and errors are shown per group, and reduced motion is respected.

This is the goal. Global search, link fields, search fields and the type picker already share one result list in the panel. All but search fields also share one palette, where a command can ask its next question. What it does now:

| Part | State |
| --- | --- |
| Ranges | Built for everything `ReadCollection` answers. A range has 100 rows and is asked for by position, from 25 rows before it is needed. The first range, the ranges near the screen and those with a selected or previewed row stay. Reading on from a known row is not built |
| Focus on the same row | Built in the shared list |
| Order waits | Built for global search and for pickers over authored resources: link fields, Move to and published collections. A notice below the list offers the new order. Opting into moving at once is not built |
| Pickers in place | Built for search fields, such as icons and Move to. A link field, such as tags, opens the search palette of global search in a window |
| Lost access | Built, see [when access is refused](#when-access-is-refused). The panel learns of it when a read or search is refused, not before |
| Loading and errors per group | Partly. A range that is loading shows placeholder rows. Errors name their source but stand above the whole list |
| A group as a full list | Built in global search. Pickers do not offer it |

**The order notice.** Values change in place, and rows that no longer belong go at once. Only a change that would move a row on screen waits. The new order comes when the creator asks for it, with the button or with Shift and Enter. That selects and opens nothing.

- **A row that moved far away** stays where it is shown until then, also when its new place is not loaded.
- **Focused and selected rows are found again** in the new order, also outside the loaded ranges. The earlier order stays until they are found. Then the focus follows its row.
- **Pickers and global search do the same.**

**A group as a full list.** The button in a group's header hides the other groups, and the same button brings them back. Both work by keyboard. It is the same search, so nothing is read again, and place, focus and selection stay on the way in and back. The group stays open when the text changes, also when nothing in it matches.

## Sessions, cancelling and live updates

Each open input or list owns one session. The shared search code keeps these rules:

- **Retire the old request before waiting for the next,** so nothing it still sends is shown or cached under the new text.
- **Ignore anything from a retired request:** rows, errors and completion.
- **Cancel on every exit,** also when nothing has arrived yet or starting failed.
- **Replace cached rows with the first fresh batch.**
- **Send updates only to the tab that asked.**
- **Do not resend all rows with each batch.**

Two ways of asking the realm exist side by side:

| | `ReadCollection` | `WatchRealmPresentationSearch` |
| --- | --- | --- |
| Answers | One range and the total, in one reply | Rows as they are found, until the search is done. No ranges and no total |
| Used for | Authored resources, link fields, operation candidates, published collections, values servers report | Search capabilities that an extension declares |
| When something changes | The panel reads its ranges again | The panel starts a new search when an input it reads changes |
| Leaving it | The panel ignores the reply. The realm finishes the read | The panel asks the realm to stop |

Icons use neither. The panel asks Iconify itself.

A search that finishes and a list that stays live differ in one way. For the first, ready means done. For the second, ready means the first answer is complete and changes follow.

- **Authored rows are live by reading again.** Every change to the panel's working document, saved or not, reads the first range and those near the screen again. A row outside the visible range can therefore move into it. The old rows stay until the new ones are complete.
- **Lists of stored values are not built.** They will use the recovery rules of a [watch](panel-engine-communication.md): a gap, a new epoch or a missed heartbeat loads the list again. Such a list must watch what decides membership and order, not only the rows on screen.

### How a presentation search is delivered

This is `WatchRealmPresentationSearch`. No built in field uses it yet, and only the conformance extension declares a search capability.

- **An address per search.** The panel makes a new random token for every search. The request, its updates and its cancel all use an address made of the signed in user and that token. Two tabs may send the same subscription ID and still run and cancel apart.
- **Grants separate users, the token separates tabs.** The broker lets a member start, hear and cancel only searches under their own user ID, in their own organization. Tabs of one account have the same grants, so between them the token only routes. It is not a secret boundary.
- **Only new values travel.** Updates are numbered from one. Each carries the values found since the last one, split when they do not fit one message, and the last one repeats nothing. The panel adds them up, so the rest of the panel still receives the complete list with every update and maps all its rows again.
- **Two minutes without progress ends a search** with a clear error. Sent values or changed guidance start the two minutes again. A batch that changes neither is not sent and does not count. There is no limit on the total time.
- **A stopped search first lets go of what it holds,** then tries for at most 10 seconds to say why. A panel that disappeared, or a connection that accepts nothing, therefore keeps no catalog or resources in use.
- **A missing update starts the search over once,** under a new token. If another goes missing, the search ends with an error.
- **Silence ends it in the panel too.** After 2 minutes and 15 seconds without an update the panel shows an error and asks the realm to stop. This covers a last update that never arrives.

Known limits:

- An extension that ignores cancellation cannot be stopped, and keeps what it holds until it returns.
- Nothing limits how many searches one member runs at the same time.
- A cancel can overtake the request it cancels. That search then runs until it ends or stalls.
- A reconnect or a restart begins with an empty list, so rows disappear until they are found again.

## What gets replaced

| Before | After | State |
| --- | --- | --- |
| `CollectionSource`, `SearchControls`, search result mappings | One source with key and row kept apart. The picker states the saved value. | Built, including `where` on a search field. A source as a named property with its own `where` and `orderBy` is still proposed. |
| `AuthoredPresentationHost` collections | Shared reads. It no longer sorts and projects every resource on each keystroke. | Built for pickers, which project only the rows they hold. `collectionLookup` and `collectionGraph` still project the whole collection in the panel. |
| `SearchAuthoring` and the full text index in the database | `ReadCollection` over the built in resource source, answered from [prepared text](#searching-authored-resources). Matches inside nested fields and the ownership and type filters are kept. Ranges replace the limit of 100 results. | Built. Both old parts are gone. |
| `WatchRealmPresentationSearch` | The one collection read, addressed to a tab. Search capabilities remain a kind of source that can finish. | Addressed to a tab. It is still a method of its own beside `ReadCollection`. |
| Operation candidate search, such as Move to | A view whose restriction is what the operation accepts, asked before limiting. | Built on `ReadCollection`. |
| Search surfaces in Flutter | One list with shared focus, selection and scrolling, inside each surface. | Built for global search and pickers. The inspector keeps its own rows, by [decision](#computed-rows-the-configuration-inspector). |

Not included: a player data screen and configuration rules.

### Order of work inside the change

1. **Contract:** key and row through the SDK, Skir, realm and panel. Tags use it end to end. *Built.*
2. **Realm reads:** restriction, order, range and working edits, compared with a full scan in tests. Global resource search moves to prepared text. *Built, except asking for an order.*
3. **Sessions:** one request life for all inputs, addressed to a tab. Icons and Move to move over. *Built. Icons stay a search the panel runs itself, and Move to reads ranges.*
4. **List:** continuous scrolling, focus and selection for global search and pickers. The inspector keeps its own rows and follows the same focus rule. *Built on the search code already in the panel, not on the older `features/search-shared-selection` branch.*
5. **Live updates** of authored rows. *Built by reading again.*
6. **Remove** every path in the table above, checked with `cargo xtask review leftovers`. *Not finished, see the table.*

Done means that one source serves a picker, a browser and global search with the same rows and order, that a collection without resources works end to end, and that no old path is left.

## Open and not proven

- **Names and generation** of `orderBy`, `valueCollection`, `list`, joined values and a `where` on the source itself. A search field already takes a `where`. The prototypes compiled against an experimental SDK, not the generated one.
- **Refusing a `where` early.** One that uses an operation only the panel has fails when it is first read. The SDK could refuse it when it is declared.
- **Known protagonists as a source.** The realm knows them for maintained rules. No reader for authoring exists yet.
- **The largest realm.** Prepared text is measured up to 8,000 notes. The size it must serve is not chosen.
- **Limits:** a range of 100 rows, at most 200 in one read, and a margin of 25 are first choices, not measured. The largest set the panel filters itself and the memory per tab are not chosen. Measure the time to the first useful row, bytes per search and memory before choosing.
- **Lookups and graphs in a large realm.** They still project every resource of the collection in the panel. The cost is not measured.
- **A real search capability.** Delivery is tested with made up searches only, not with a field that creators use.
- **Tests that exist:** two tabs with the same request ID, closing before the first answer, a late answer during the delay, a changed order while scrolling, the order notice in global search and in the dialog of a link field, a group as a full list, a kept row that moved outside the loaded ranges, a remembered choice that is checked again, focus in the inspector when a value changes source, a missed update of a presentation search, and access lost while browsing, refused by the broker and by the realm.
- **Nested matches outside the first range** are tested in the realm. `realm-scale` searches words in the nested text of its notes, takes a range from the middle of the matches and compares it with a full scan. A rare match that is only in nested text is checked too. The panel's tests of later ranges use made up answers, so no test shows such a match while scrolling in the panel against a real realm.
- **Tests that are missing:** that panel test, and a missed authoring update while a range loads.
