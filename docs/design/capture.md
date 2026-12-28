# Capture

> **Built in another form (#684).** Each button of a field sends an ordinary exposed event that names the player and the field, such as `UsePosition(player, into)`. A rule on the player's server reads the value and calls `into.fill(value)`, or `into.unavailable(reason)`. That saves nothing. The panel engine, which proved the user, has the realm save the value as an edit of that user, against what they saw when they clicked. There is no `Capture` event, no `captureButton`, no `CaptureContext` and no formula that travels. The [node 10 design](node-10.md) has the reasons. The steps below are the older sketch and say where V1 differs.

An author can copy the exact value shown in the inspector, or ask a Minecraft tool to sample a value on the player’s engine. Both operations are [guarded draft edits](authoring-writes.md#editing-a-saved-draft). This example describes the latter.

It works for positions, locations, blocks, rotations, items and player names.

## End to end

A creator clicks Capture on a teleport entry's `Location` field, and the target's position lands in that field.

### 1. The player's values are mirrors

The built live values are `protagonist.position`, `protagonist.rotation`, `protagonist.targetBlock`, `protagonist.hands` and `protagonist.inventory`. The buttons do not read them: a rule samples the player at the click (`PaperSample`).

### 2. Each type says what to capture

```kotlin
object LocationEditor : LocationPresentation {
    override val roles = setOf(PresentationRole.INSPECTOR)

    override fun LocationPresentationScope.present() {
        section(header = {
            captureButton("Capture", "protagonist.position.location")
        }) { remainingFields() }
    }
}

// Other types: only the lines differ.
captureButton("Standing on", "protagonist.position.block")   // BlockLocation
captureButton("Looking at", "protagonist.lookingAt")         // BlockLocation
captureButton("Held item", "protagonist.heldItem")           // Item
```

### 3. One event and one button, in core

```kotlin
@TypewriterType(id = CAPTURE_TYPE_ID)
data class Capture(
    @EventSubject val player: Protagonist,
    val formula: Formula,
    val into: BoundPath<*>,
    val baseline: EditBaseline,
) : Event

fun HeaderScope.captureButton(text: String, formula: String) =
    button(HeaderItemId(text)) {
        icon(literal("crosshair"))
        label(literal(text))
        action(emit(CaptureAction(
            player = context.read(EditorContext.targetProtagonist),
            formula = literal(Formula(formula, emptyList())),
            into = valueLocation,
            baseline = savedBaseline,
        )))
    }
```

### 4. The click

Freeze the enabled target, field and saved baseline at the click. Flush pending local changes to this field first. Copying an already displayed value uses those exact bytes. For a live sample, the gateway validates the exposed operation and named session, attaches `Origin` and addresses that Minecraft connection. The engine validates the formula and type against the checked catalog. A capture requiring published behaviour also pins its publication. Ordinary draft writes can proceed while publication is blocked.

The example shows the engine side of a single click. The adapter must reconstruct the saved facts from the click and validate the target. An `EditBaseline` is a local SDK object. On the wire those facts are the `FieldEditBasis` of a `FieldEditAsk`, which the panel makes once at the click. For a tool that spans several ticks, create one `EditReads` on grab and reuse it on release so intervening edits to anything the tool read can refuse the save.

### 5. The engine runs the formula and saves

In V1 the rule reads the value and calls `into.fill(value)`. It saves nothing. The panel engine then asks the realm to save that value in that one field, as a commit of the user (`CommitFieldEdit`). A mirror read that misses waits for the next tick end ([live-data.md](live-data.md)).

```kotlin
@Rule
suspend fun Capture.write(
    target: PaperProtagonist,   // runs only where the player is live
    formulas: FormulaRuntime,
    realm: RealmAuthoring,
    origin: Origin,
): EditOutcome<Unit> {
    val context = CaptureContext(target.protagonist)
    val value = when (val result = formulas.evaluate(formula, into.expected, context)) {
        is Evaluation.Value -> result.value
        is Evaluation.Failed -> fail(result.reason)
    }
    return realm.edit(
        reads = baseline.reads(),
        initiatedBy = origin.principal,
    ) { into.set(Var.value(value)) }
}
```

### 6. The result comes back

The generated action adapter consumes the returned `EditOutcome`. Only `Committed` gives `Done` with the commit id for history and undo. Map an edit refusal to `Failed(reason)` and unresolved admission to `Unknown` with its submission key. Exercise all three through the tab. A lost action reply can leave the tab without a key. Query authorized history by the original occurrence before offering a new capture. Reconcile a lost reply using the same submission key and frozen bytes. Never resample on a retry. Show an uncertain result when no receipt can be recovered.

## Custom events stay

An extension can explicitly expose a typed action with its own validation. An extension fills a field from the game in the same way as the built buttons: an event with the player and the field, an `ExposedEvent` that says which panel users may send it, and a rule that fills the field.

```kotlin
@TypewriterType(id = "...")
data class UseLocation(val protagonist: Protagonist, val into: BoundPath<Location>) : Event   // `player` in V1, `protagonist` in the chain pull requests

class UseLocationInPanel : ExposedEvent<UseLocation> by panelUsersMay(UseLocation::class)

@Rule
suspend fun UseLocation.giveLocation(player: PaperSample) =
    when (val found = player.of(NO_PLACE) { position.location }) {   // NO_PLACE is an EventReason of the extension
        is Sampled.Found -> into.fill(found.value)
        is Sampled.Missing -> into.unavailable(found.reason)
    }

// In the type's presentation.
button(literal("Use player location"), emit(UseLocationAction(context.read(EditorContext.targetProtagonist), boundPath())))
```

## When things go differently

| Case | What happens |
| --- | --- |
| Target quits first | No holder, so `NotHandled` right away. The button was already disabled. |
| Looking at the sky | The rule answers `unavailable`, and the panel says: The player looks at no block close enough. |
| Field deleted meanwhile | The edit is refused, so the tab gets `Failed(reason)`. |
| Field held a formula | Replaced by the plain value. Undo brings it back. |
| Unapproved operation or invalid formula | Refuse before evaluation. Check the actor, exposed action, allowed inputs and field type. |
| Item with a component that Typewriter cannot fully read | Nothing is copied, and the panel says what would be lost. |
| Started in game | Not in layer 10. Commands (layer 5) emit the same event later. |

## Live formula values

Not part of this. A one time run is a different path from a value that keeps updating. Live values (scenario B2) are built: a presentation shows a live value with `watch` ([live-gameplay-and-editing.md](live-gameplay-and-editing.md#extension-contract)), and a rule follows a formula through `Watched<T>`.

