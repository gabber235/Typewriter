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

A [domain](domains.md#4-the-creator-picks-it) works the same way. An extension declares `MythicSkill` and reports skill names. The shared domain source groups reports from all engines into one row per name, with the reporting engines as detail. The picker, formula completion and the existence check read that one source.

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
- Changes to stored values reach the browser through `WatchValues`, which node 9b builds. Until then this view refreshes on demand. Authored rows update live from the first version.

### Computed rows: the configuration inspector

The configuration part of an inspector lists one row per field, with its value and where that comes from. It has no search text and nothing to pick. Its key is the subject, the configuration use and the field, so pinning a value changes the row's source and keeps the focus on it.

Node 12 delivers this as `InspectResource` with a revision per edit. It remains a small complete answer that is replaced as a whole. Move only its rows and focus onto the shared list. Do not give it a search session.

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
- **Carry the key with the row everywhere.** Today collection search passes only the row on to its result mapping (`portable_search_sources.dart`).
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

## What the creator sees

- **Global search** keeps separate groups for commands, resources and other contributions. It is as tall as its results need. Opening a group continues the same search as a full list.
- **A picker field** opens in place and shows its saved value when closed.
- **Lists scroll without end.** The panel asks for ranges, by position where the source can, otherwise from a known row. Far away rows are dropped. An unknown total is shown as unknown.
- **Focus stays on the same row** when rows move, arrive or leave. A new result never selects or opens itself.
- **Values update in place, order waits.** While someone browses, a change in order shows a notice. A ranking that must stay live can opt into moving at once.
- **Lost access is immediate.** Rows, previews and caches are cleared.
- Loading and errors are shown per group, and reduced motion is respected.

## Sessions, cancelling and live updates

Each open input or list owns one session. These rules answer faults found in the current code:

- **Retire the old request before waiting for the next.** Today a request that finishes during the delay is cached under the new text.
- **Ignore anything from a retired request:** rows, errors and completion.
- **Cancel on every exit,** also when nothing has arrived yet or starting failed.
- **Replace cached rows with the first fresh batch.** Today old rows stay in front of new ones until the search ends.
- **Send updates only to the tab that asked.** Today every tab receives every search update of the realm and drops what is not its own.
- **Do not resend all rows with each batch.** Today each snapshot repeats everything found so far.

A search that finishes and a list that stays live differ in one way. For the first, ready means done. For the second, ready means the first answer is complete and changes follow. Live lists use the recovery rules of [`WatchValues`](panel-engine-communication.md): a gap, a new epoch or a missed heartbeat loads the list again.

A row outside the visible range can move into it. A live list therefore watches what decides membership and order, not only the rows on screen.

## What gets replaced

| Today | After |
| --- | --- |
| `CollectionSource`, `SearchControls`, search result mappings | One source with key and row kept apart. The picker states the saved value. |
| `AuthoredPresentationHost` collections | Shared reads. It no longer sorts and projects every resource on each keystroke. |
| `SearchAuthoring` and `SurrealAuthoringSearchRepository` | The built in resource source. Keep the text index, matches inside nested fields, ownership and type filters, and ranking. Drop the limit of 100 results. |
| `WatchRealmPresentationSearch` | The one collection read, addressed to a tab. Search capabilities remain a kind of source that can finish. |
| Operation candidate search, such as Move to | A view whose restriction is what the operation accepts, asked before limiting. |
| Search surfaces in Flutter | One list with shared focus, selection and scrolling, inside each surface. |

Not included: a player data screen, configuration rules, engine reports for domains.

### Order of work inside the change

1. **Contract:** key and row through the SDK, Skir, realm and panel. Tags use it end to end.
2. **Realm reads:** restriction, order, range and working edits, compared with a full scan in tests. Global resource search moves over.
3. **Sessions:** one request life for all inputs, addressed to a tab. Icons and Move to move over.
4. **List:** continuous scrolling, focus and selection. Global search, pickers and the inspector rows use it.
5. **Live updates** of authored rows.
6. **Remove** every path in the table above, checked with `cargo xtask review leftovers`.

Done means that one source serves a picker, a browser and global search with the same rows and order, that a collection without resources works end to end, and that no old path is left.

## Open and not proven

- **Names and generation** of `where`, `orderBy`, `valueCollection`, `list` and joined values. The prototypes compiled against an experimental SDK, not the generated one.
- **Checking a `where` on the realm.** It has to become a portable expression.
- **The shared selection branch** (`features/search-shared-selection`) has the focus and list picker this needs, but is 100 commits off `features/v1` with no pull request. Decide at the start whether to bring over those parts or rebuild them.
- **Known protagonists as a source.** The realm knows them for maintained rules. No reader for authoring exists yet.
- **Limits:** range size, margin, largest set the panel filters itself, memory per tab. Measure the time to the first useful row, bytes per search and memory before choosing.
- **Tests that must exist:** two tabs with the same request ID, closing before the first answer, a late error during the delay, a changed order while scrolling, a missed update during loading, a match in a nested field outside the first range, and access lost while browsing.
