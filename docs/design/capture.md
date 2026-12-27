# Capture

> See the [node 10 design](node-10.md) for the current proposal. Use ordinary exposed actions and guarded edits. The capture event and formula transport below are superseded.

An author can copy the exact value shown in the inspector, or ask a Minecraft tool to sample a value on the player’s engine. Both operations are [guarded draft edits](authoring-writes.md#editing-a-saved-draft). This example describes the latter.

Nothing here is built yet. See [Not proven](#not-proven).

## End to end

A creator clicks Capture on a teleport entry's `Location` field, and the target's position lands in that field.

### 1. The player's values are mirrors

Copies made at tick end, only while someone reads them. The capture never touches Bukkit itself.

```kotlin
@Rule fun Tick<EveryTick>.position(player: PaperPlayerState): PlayerPosition =
    Mirror(player.protagonist, player.location.fromPlatform<Position>())

@Rule fun Tick<EverySecond>.heldItem(player: PaperPlayerState) =
    HeldItem(player.protagonist, player.inventory.itemInMainHand.fromPlatform())

@Rule fun Tick<EveryTick>.lookingAt(player: PaperPlayerState): LookingAt? =
    player.getTargetBlockExact(5)?.let { LookingAt(player.protagonist, it.fromPlatform()) }
```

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

The example shows the engine side of a single click. The adapter must reconstruct the saved facts from the click and validate the target. An `EditBaseline` is a local SDK object. The wire representation of those facts still needs a contract and a test. For a tool that spans several ticks, create one `EditReads` on grab and reuse it on release so intervening edits to anything the tool read can refuse the save.

### 5. The engine runs the formula and saves

`BoundPath` already carries the expected type (`TypedPath.kt`), so the formula is checked against the field. A mirror read that misses waits for the next tick end ([live-data.md](live-data.md)).

```kotlin
@Rule
suspend fun Capture.write(
    target: PaperPlayer,   // runs only where the player is live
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

An extension can explicitly expose a typed action with its own validation. A custom capture still uses the baseline from the start of the gesture.

```kotlin
@TypewriterType(id = CAPTURE_LOCATION_TYPE_ID)
data class CaptureLocation(@EventSubject val player: Protagonist, val into: BoundPath<Location>, val baseline: EditBaseline) : Event

@Rule
suspend fun CaptureLocation.capture(target: PaperPlayer, realm: RealmAuthoring, origin: Origin): EditOutcome<Unit> {
    val location = target.location.fromPlatform()
    return realm.edit(
        reads = baseline.reads(),
        initiatedBy = origin.principal,
    ) { into.set(Var.value(location)) }
}

// In the type's presentation.
button(HeaderItemId("capture")) {
    action(emit(CaptureLocationAction(
        into = valueLocation, player = context.read(EditorContext.targetProtagonist), baseline = savedBaseline,
    )))
}
```

## When things go differently

| Case | What happens |
| --- | --- |
| Target quits first | No holder, so `NotHandled` right away. The button was already disabled. |
| Looking at the sky | `LookingAt` has no value, so the bare read gives `Failed(NoValue)`. The panel needs a friendlier message than that. |
| Field deleted meanwhile | The edit is refused, so the tab gets `Failed(reason)`. |
| Field held a formula | Replaced by the plain value. Undo brings it back. |
| Unapproved operation or invalid formula | Refuse before evaluation. Check the actor, exposed action, allowed inputs and field type. |
| Item with a component that has no record yet | That component is not captured, with no notice. See [item components](minecraft-types.md#components). |
| Started in game | Not in layer 10. Commands (layer 5) emit the same event later. |

## Live formula values

Not part of this. A one time run is a different path from a value that keeps updating. Live values (scenario B2) should use `Watched<T>` and the tab's watch from layers 8 and 9; that is not traced yet.

## Not proven

- **Formula from a tab.** Content formulas are checked by the realm. This one is checked first on the engine, and that path is not designed yet.
- **Formula text in a presentation.** KSP cannot check it. It should be checked when the catalog loads; whether that fits is not confirmed.
- **`BoundPath<*>` as an event field.** KSP rejects `Ref<_, *>` (`star_reference_target.kt`), so this may need another form.
- **Which engine.** `PaperPlayer` ties the handler to Paper, so another engine needs its own one line handler.
- The generated bindings and game interaction still need real stack coverage.
