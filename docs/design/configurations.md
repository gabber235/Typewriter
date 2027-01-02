# Configurations

The realm owns one ordered collection of configuration sets. A creator can work on a set from that collection or change a single field while inspecting a book or entry. Both paths edit the same resources.

Built in #629, which includes checked patches, defaults, removal, contextual reads, publication checks and working inspector observations. Check [the build graph](build-graph.md) for integration status. The workspace and inspector interactions below describe the intended outcome.

## A message in the Dragon book

Suppose an extension adds a prefix and a formatting function to messages. Its prefix defaults to an empty string. A creator sets a realm prefix of “Welcome ” and gives the Dragon book “Beware ”. One entry changes only its formatting function.

| Action | Prefix on the entry | Source |
| --- | --- | --- |
| Open the entry | Beware | Dragon book |
| Change the book prefix to “Halt ” | Halt | Dragon book |
| Pin the current prefix on this entry | Halt | Entry |
| Change the book prefix to “Stop ” | Halt | Entry |
| Remove the entry prefix | Stop | Dragon book |
| Remove the book prefix | Welcome | Realm |

The entry retains its formatting function through every step. Removing that last local assignment also removes the managed set. A named set created independently can stay empty.

## Declaring a use

An extension defines an ordinary typed record. A named binding on the owning type identifies which style to read and gives the use a stable slot. Two slots on an entry may read the same style. A field that happens to have that type does not opt in.

The basic extension binds its message style like this.

```kotlin
object MessageAuthoring : Authoring {
    val rules = MessageStyleDefinition.rules {
        prefix { default("") }
    }

    val style = SimpleMessageActionEntryDefinition.configured(MessageStyleDefinition)
}
```

An engine rule on a candidate or triggered entry reads a style through the same suspending reader as its other fields. A creator function suspends on each invocation so a cold stored input can load before the function returns.

```kotlin
@Rule
suspend fun Triggered<SimpleMessageActionEntry>.send(chat: HasChat) {
    val style = configuration(MessageAuthoring.style)
    val format = style.format()
    chat.send(format(style.prefix(), message()))
    complete()
}
```

Maintained storage rules receive `Values<R>` and read their own fields. They cannot capture an engine configuration that could change outside the recorded transaction. Code without an owning entry declares its use on `ConfigurationsDefinition` and asks for a `RealmSettings` parameter. Only rules that answer one occurrence can take it. Event subscriptions such as `TickSubscription` continue to determine when handlers run.

## Defaults and authoring

A default is a checked catalog value or a checked formula. It remains available when a field is omitted. A one time initializer supplies authored data during preparation. Resuming a prompt reuses the captured result. A reset never runs an initializer. Kotlin constructors build complete native values. Reading a default never calls a constructor to discover what it would supply.

A field can inherit a default from an interface. Follow the override graph, count a shared origin once and keep the most specific declaration. Two unrelated surviving origins require an explicit override. Check the winning value against the applied field type and accumulated rules. Include the declaring field and the value in catalog identity. Leave out the artifact that supplied them, since a realm and its engine package the same rules in different artifacts and must agree on every definition.

Setup and patch builders share generated functions on `Writes<T>`. Nested contribution blocks are available on `Contributions<T>`. Generic targets take typed arguments, for example `EnvelopeDefinition.of(CaptionDefinition)`.

```kotlin
val local = MessageStyleDefinition.patch {
    prefix("Dragon: ")
}
```

The catalog derives `Patch<T>` from a concrete applied record. A patch keeps the original keys, field owners and guarantees. It supplies no fallback of its own. An omitted key contributes nothing, even when the style has a default. The ordinary admission walk checks supplied values at their full paths.

| Authored state | Effect |
| --- | --- |
| Key absent | Continue to the next source |
| Explicit null | Supply null wherever the type permits it |
| Empty text, false, zero or an empty collection | Supply that value |
| Value equal to the current inherited value | Keep the explicit assignment |
| Formula | Evaluate in the context of this use |
| Unfinished input | Keep it visible during editing and report it before publication |

Ordinary concrete record fields compose recursively. Writing one child preserves the other children. Collections replace as units and require complete elements. A type parameter is an atomic field even if one application happens to substitute a record. Nullable values, formulas and case selections retain their own boundaries. Never combine children across a null or incompatible case. Editing below a formula must preserve the expression or require an explicit replacement.

Stored reads drive persistence, change comparisons and removal. Effective reads drive display, formulas and gameplay. A field removal deletes its authored key. Prune implicit empty parents while retaining explicit choices. Clearing a collection item and marking unfinished input are separate operations.

## Ownership and precedence

The Configurations section and each `ConfigurationSet<T>` are separate compilation units. The section owns the ordered links. Each set carries its applied style type, patch and one application mode.

| Mode | Applies to | When a target is deleted |
| --- | --- | --- |
| Realm | Every use of that style | No target link |
| Targeted | The listed resources and their descendants | Clear the link and retain the set |
| Managed | One resource and its descendants | Delete its local set |

An empty target list applies nowhere. The two target relations need different deletion policies. Deleting a set never deletes a target.

For each use, visit the subject, then its owners from nearest to farthest, then the realm. At each level visit matching sets in section order. Count each set once at its nearest match. For each leaf take the first contribution, then the extension default if none supply it. Only explicit reordering changes precedence. Grouping and sorting the workspace are presentation choices.

For example, R targets a book and S targets both that book and entry A. R precedes S in section order. A reads S then R. Its sibling B reads R then S. An expression in R that reads `inherited` therefore has different continuations for A and B.

## Publication and evaluation

Publish ordinary resources, links and checked expressions. Derive the source chain through one query shared by the realm and engine. Track absent matches, ownership, order and target links. A contextual read includes the subject, binding slot, applied type, field path, position in the chain and the context required by its continuation. Keep the original authored location for diagnostics.

An `inherited` read continues below the current source for that field. Evaluate it lazily. Use the existing formula checker, evaluator and cycle diagnostics. A player input is evaluated when read. Two players can therefore see different messages from one publication.

Validate contributions independently, then check every required field at each use. Recheck old and new consumers when a set moves, changes order or disappears, including consumers whose own bytes did not change. Check creator function signatures and dependencies. An invalid replacement leaves the current selection active. No copied resources or separate manifest are needed.

## Inspector interactions

The realm workspace lists all sets and makes realm scope and precedence visible. The book and entry inspectors show available styles even before the first set exists. Show the effective value and source first. A creator can inspect lower sources, navigate to a shared set and see affected targets before editing it. Without a player preview, show the expression and source.

A creator adds a shared set from the workspace by choosing a style, a name and whether it applies to the entire realm. It starts empty and goes last, so it never overrides an existing set by appearing. A set for selected places applies nowhere until it gets a target. The set's own inspector edits its values and scope for every use. Clearing the last value keeps a shared set.

Many styles are found by searching for their name, their fields or the sets that give a value. Styles that nothing sets are listed shortly, after the ones in use.

A creator can take a whole style away from a resource. That deletes its managed set and takes it out of the targets of every shared set of that style. A shared set without another target goes too, since it would apply nowhere. The button says all of that before it is held. What comes from an owner or the realm stays, and is removed where it is set.

A copied resource keeps how it behaves. Its managed sets are copied with it, and it joins the targets of every shared set its original was chosen for. Such a set imports a copied book the way it imports the original.

Browsing and cancelling write nothing. The first override creates one managed set for the target and applied style ahead of reusable matches at that target. The set and leaf are one atomic edit. Check uniqueness at commit. A stale concurrent edit must refresh and prepare again. Guard the entire local patch before deleting its last field and guard observed inputs when pinning a displayed value.

Keep the row visible after reset and name the next source. Preserve focus and pending input across refreshes. Ordinary discard handles working changes. Committed undo belongs to general history.

General inspector contributions let another feature add a section. Computed rows read a captured working view including unsaved edits. Use stable row identities, reject stale replies and recheck permissions and edit expectations in the realm. The panel renders the result without reconstructing the cascade. Search can evolve separately.
