# Migrations

How data outside the content follows when content or a type changes. Designed, not built: all of this is node 28 in [build-graph.md](build-graph.md), and and `XMigrations`, `MigrationScope`, `PendingMigration`, the dry run and the revision step do not exist in the code yet. `RealmCheckProvider`, `ValueAdmission` and `FitOf` do.. One mechanism covers both cases:

| Trigger | Who writes the step | `old` is | Runs |
| --- | --- | --- | --- |
| A creator changes content (a variable's type, a removed quest stage) | The content type's generated `XMigrations` hook, with creator inputs | The last published view | At publication |
| A developer ships a new revision of a Typewriter type | The developer of that type | The previous revision's view | At publication of the content that uses the new revision |
| A host still holds legacy 0.9 data | The importer (a separate one time tool) | Not applicable | Once per host |

These are content and data migrations. They are unrelated to the realm's database schema patches (`MigrationResources` in `services/runtime/realm`).

## When a migration is needed

A migration is needed when content changes and something outside the content must follow: stored data or running interactions.

| Change | What the migration does |
| --- | --- |
| A variable's type changes | Converts every stored value with a conversion formula; the default clears the values. A Deadline Event reads the converted value, so its deadline follows (plan in layer 28) |
| An instance key is renamed | Moves the instance's stored data to the new key (through the book's migration) |
| A quest stage is removed | Moves protagonists off the removed stage |
| A running step is removed | Moves or ends the interactions running it |
| A variable's keys change, or one value becomes fields | See [Keys and fields](#keys-and-fields) |

No migration is needed when:

- A variable is renamed. Storage is keyed by entry id, so the data stays.
- Every stored value still passes `ValueAdmission` for the new shape. Widening `Int` to `Int?` is an example.

Stored values and variables are explained in [stored-data.md](stored-data.md).

## The `XMigrations` hook

KSP generates one hook per content type, `XMigrations`, with the function `fun XMigrationScope.migrate()`. The hook is live on the realm: it reruns while the creator edits.

- `old` is the last published view of the content.
- `new` is the draft.
- `input(name, type, default)` asks the creator for a value the migration cannot decide alone.
- The result is decided `Changes`, the same storage operations a transaction commits (see [stored-data.md](stored-data.md)).

For the `Variable` static entry the hook compares type and keys and asks for a conversion formula:

```kotlin
// Generated hook for Variable<K, T>. Sketch of the body; see Open.
fun VariableMigrationScope.migrate() {
    // old = last published Variable, new = the draft
    if (old.type == new.type && old.keys == new.keys) return
    // Ask the creator how an old value becomes a new one.
    // The default clears the stored values.
    val convert = input("convert", type = new.type, default = clear)
    // Produce Changes that rewrite every stored value of this variable with convert.
}
```

Reading `old` needs two realm capabilities: a read of the last published view, and read only access to stored data while editing (for dry runs).

## `PendingMigration`

Creator inputs are stored as ordinary content in a core resource:

```kotlin
PendingMigration(owner, inputs: Map<String, Var<*, MigrationScope>>)
```

- `owner` is the content whose change needs the migration.
- Each input is a `Var`, so it is a value or a formula with the ordinary editor, presentation, and Apply flow (see [formula-language.md](formula-language.md)).
- `MigrationScope` is the scope those formulas see; it contains `old`.
- Unfinished inputs block publication.

## The conversion formula

Changing the type of a variable that already has values shows a conversion formula from the old shape to the new one, as an ordinary field.

Example: the `coins` variable changes from `Int` to `String`.

```
"${old} coins"
```

- The default clears the values. The creator replaces it with a formula when the data must survive.
- The formula is a creator formula, not a v1 portable expression.
- For a key, see [Keys and fields](#keys-and-fields).

## Checks while editing

The realm checks migrations through the existing `RealmCheckProvider`, computed through the query graph:

| Finding | Level | Effect |
| --- | --- | --- |
| Unfinished migration inputs | Error | Blocks publication |
| A migration dry run fails (for example the conversion formula fails on a stored value) | Error | Blocks publication |

A dry run evaluates the migration against the real stored values, read only, on every edit. The finding shows on the causing field with a quick fix where possible.

## The publication transaction

All pending migrations run in the publication transaction, together with switching the content.

1. The draft's checks pass.
2. Every `PendingMigration` produces its `Changes`.
3. The content switches to the draft.
4. Both commit as one transaction.

- Any failure changes nothing: no data is converted and the old content stays live. The publication shows the error.
- Change operations are applied by the realm's storage, which needs no engine running, so offline protagonists are migrated too.
- After the commit, `Changed<T>` handlers run as for any other transaction.
- Running interactions see the new content through hot publish (see [interactions.md](interactions.md)).

Rolling a production realm back to an earlier revision is a realm mode feature, not part of a migration: see [../vision/realm-modes.md](../vision/realm-modes.md).

## Keys and fields

What a [variable](stored-data.md#variables) holds or is kept for can change after it has data. A key is no exception to the rest of this record: the realm sees that stored rows no longer fit, asks for a formula as a [pending migration](#pendingmigration), tries it on the real data while the creator edits, and runs it at publication. The default clears.

| Change | What happens |
| --- | --- |
| A field is added | Nothing to convert. It reads its default |
| A field is removed, or a field's type changes | The conversion formula, for that field |
| One value becomes fields, or the other way | The conversion formula, and the editor lists each formula that must change |
| A key is added | A formula for the new key, where `old` is the value and the old keys are in scope |
| A key is removed | A formula that brings together what now has the same keys, where `old` is the list of those values |
| A key's type changes, or a choice is removed from a key's list | A formula from the old key to the new one. Everything that has the thing as a key, or points to it, moves with it |
| The variable is deleted | Its things end, as with a [drop](stored-data.md#drop). The review shows how much that takes along |

For `coins`, kept for each `protagonist`:

```
// the key `world` is added. Alice has 120: in which world?
world = (the world Spawn, picked as a plain value)

// the key `world` is removed again. Alice has 70 and 50: what is left?
value = old.sumOf { it }
```

- After any other change, two rows that end up with the same keys fail the dry run.
- A key that becomes empty ends the thing.
- Moving everything keyed by one thing is new, and renaming a book instance needs it too.

The rows and formulas of this table are a sketch for layer 28. That key changes go through a migration is settled.

## Books

Instance changes run through the book's generated hook (decided 2026-11-05).

| Change | What happens |
| --- | --- |
| Instance added | New copies with no data |
| Instance removed | Its identities end, so its data goes by the owner rule. The dry run shows how much |
| Instance renamed | The hook asks which old key became the new one, then moves the data. The default clears, as with other migrations |
| First instance added to a book with data | The same question: the root copy's data moves to an instance |
| `New` embed added, removed, or renamed | The same as an instance added, removed, or renamed; its key is the embed's name ([book-composition.md](book-composition.md#3-the-embed)) |
| First `New` embed of a book with root data | The same question as a first instance |
| Embed switched from `New` to `Existing` or `All` | Its copy ends, as for an instance removed |

Moving uses the same step as [a changed key](#keys-and-fields).

## Developer migrator

Developer defined stored types are Typewriter types, because they are persisted. They carry an id and a revision, like entry and configuration data:

```kotlin
@TypewriterType(id = "...", revision = 2)
data class Friendship(@Key val pair: Set<Protagonist>, val level: Int) : Stored
```

When a type's revision changes, the migrator is the same step as a content migration:

- `old` is the previous revision's view, `new` is the current one.
- It produces `Changes` that run in the publication transaction.
- It uses the same checks, dry runs, and all or nothing rule.

Types without a revision never migrate this way:

- Types declared by content (`content(resource, key)` ids, revision 1: creator types and inline types on a resource's `types` list, a book's `V` derived by `bind`) change through publication and content migrations; `FitOf` flags values that no longer fit.
- Function types are structural and have no id.

## Importer for 0.9

The importer moves legacy 0.9 content and data into the new model once per host, then never runs again. It is a separate tool, not a migration step. See [../vision/importer-and-migrator.md](../vision/importer-and-migrator.md).

## Open

- Whether a [requirement](stored-data.md#requirements) can stop a migration, such as `value != null` on `party` when the `Party` variable itself is deleted. A failing dry run would block the publication and name it.
- Whether a conversion formula may read other stored values.
- The exact body API of `migrate()`: how it returns `Changes`, and how `input` names a type and a clearing default.
- How a developer writes the step between two type revisions (the shape of the revision hook for Kotlin types).
- How the importer detects legacy 0.9 data on a host and asks to import it.
