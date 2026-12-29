# Dialogue, chat, and input

How a dialogue reaches the player: who owns the chat, how chat history works, who gets the hotbar and the keys. Steps and clashes themselves are in [interactions.md](interactions.md). Layer 16 rough design of 2026-11-05.

**To be designed again (2026-12-28).** Dialogues are part of the new design of [interactions](interactions.md) as a whole, and the Holds they use are replaced by [overrides](overrides.md#what-replaces-a-hold) (node 15). So this whole record is input and not a plan to build. Settled is only how a dialogue behaves for several players ([interactions.md](interactions.md#several-players-in-one-interaction)).

Nothing here is built yet. See [Not proven](#not-proven).

## End to end

Scenario: the smith asks "What do you need?" with Repair, Buy, and Leave. The player scrolls to Buy and presses the key.

### 1. The entry

```kotlin
@TypewriterType(id = "...")
data class Option(
    val text: Var<RichText, PlayerContext>,
    val available: Var<Boolean, PlayerContext> = Var.Value(true),
    val triggers: List<Link>,
    val refused: List<Link>,   // refusals follow only the entry's own links today
    val changes: Var<Changes, InteractionContext>,
)

class OptionDialogueEntry(
    /* page, name, placement, inputs, condition, triggers, refused, changes */
    override val rules: StepRules = StepRules(),
    val speaker: Var<RichText, PlayerContext>,
    val text: Var<RichText, PlayerContext>,
    val duration: Var<Duration, PlayerContext>,
    val options: List<Option>,
) : StepEntry

object OptionAuthoring : Authoring {
    val style = OptionDialogueEntryDefinition.configured(OptionDialogueConfigurationDefinition)
}

data class Chosen(val index: Int?)   // empty when there was nothing to choose: what this entry gives the entries behind it

@TypewriterType(id = "...")
data class OptionDialogueConfiguration(
    val format: Var<
        (speaker: RichText, message: RichText, options: RichText, key: RichText) -> RichText,
        PlayerContext,
    > = ...,
    val optionDelay: Var<Duration, PlayerContext> = Var.Value(100.milliseconds),
)
```

### 2. Core chat

V1 has `HasChat.send(message: String)` and, for formatted text, `HasRichChat.send(message: RichText)`. This design needs a second way to send, which passes a held chat. The sketch below writes both as one trait.

```kotlin
interface HasChat {
    fun send(message: RichText)         // through the server: a ChatHold blocks it
    fun sendPacket(message: RichText)   // wire.send: passes the wire handler, so nothing blocks it
}

data class ChatHold(@Key val who: Protagonist) : Hold   // no data: "this chat is held"

@TypewriterType(id = "...")
data class ChatSent(val protagonist: Protagonist, val message: RichText) : CancelableEvent

class ChatHistory(private val keep: Int = 100) : Runtime {
    private val lines = ConcurrentLinkedDeque<RichText>()   // written and read from worker threads
    val recent: List<RichText> get() = lines.toList()
    fun add(message: RichText) {
        lines.addLast(message)
        while (lines.size > keep) lines.pollFirst()
    }
}

// Pure helpers over the history, ported from legacy composeDarkMessage and resendMessages.
fun ChatHistory.over(screen: RichText): RichText    // blank lines, dark history, then the screen
fun ChatHistory.batches(): List<RichText>           // blank lines and all lines, split by packet size

@Rule fun ProtagonistJoined.history() = ChatHistory()
@Rule fun ChatSent.block(hold: ChatHold): Verdict = deny()
// Asking for Outcome also sees denied events, so blocked messages are recorded too.
@Rule fun ChatSent.record(history: ChatHistory, outcome: Outcome) = history.add(message)
// Fires only after the grace, and a next holder inside the grace keeps the same Hold.
@Rule fun Removed<ChatHold>.restore(chat: HasChat, history: ChatHistory) =
    history.batches().forEach(chat::sendPacket)
```

A step that only needs the chat quiet stops here:

```kotlin
@Rule fun Running<MinigameEntry>.quiet(who: Protagonist) = ChatHold(who)
```

### 3. The dialogue package

Shared by the dialogue kinds, not core. `doneAt` and `render` belong to dialogues, so a custom entry that holds the chat never sees them.

```kotlin
interface DialogueView : Live {
    val step: Step
    val who: Protagonist
    val doneAt: Instant
    fun render(at: Instant): RichText
}

// Exists only while animating, so the every tick handler has nothing to run otherwise.
data class Animating(
    @Key val step: Step,
    @Key val who: Protagonist,
    val view: DialogueView,
) : Live

@Rule fun DialogueView.animating() = Animating(step, who, this).takeIf { now < doneAt }

fun HasChat.draw(view: DialogueView, history: ChatHistory) =
    sendPacket(history.over(view.render(now)))

@Rule
fun <V : DialogueView> Added<V>.draw(chat: HasChat, history: ChatHistory) = chat.draw(value, history)

@Rule
fun <V : DialogueView> Changed<V>.draw(chat: HasChat, history: ChatHistory) = chat.draw(new, history)

@Rule
fun Tick<EveryTick>.animate(animating: Animating, chat: HasChat, history: ChatHistory) =
    chat.draw(animating.view, history)

@Rule
fun <V : DialogueView> Tick<EverySecond>.keep(view: V, chat: HasChat, history: ChatHistory) =
    chat.draw(view, history)
```

### 4. What the option dialogue asks for

Only a `Hold` from a `Running` clashes. `Live` values from a step never do.

```kotlin
data class ShownOptions(@Key val step: Step, @Key val who: Protagonist,
    val options: List<Int>) : Live
data class Selected(@Key val step: Step, @Key val who: Protagonist,
    val index: Int, val among: List<Int>) : Live
data class TypingSkipped(@Key val step: Step, @Key val who: Protagonist,
    val at: Instant) : Live

data class OptionView(
    @Key override val step: Step,
    @Key override val who: Protagonist,
    val format: (RichText, RichText, RichText, RichText) -> RichText,
    val speaker: RichText,
    val text: RichText,
    val options: List<RichText>,
    val shown: List<Int>,
    val selected: Int,
    val key: ConfirmationKey?,
    val typingFrom: Instant,
    val typedAt: Instant,
    val optionDelay: Duration,
) : DialogueView {
    override val doneAt get() = typedAt + optionDelay * min(4, options.size)

    override fun render(at: Instant): RichText {
        val fraction =
            if (typedAt <= typingFrom) 1.0 else (at - typingFrom) / (typedAt - typingFrom)
        val count = ((at - typedAt) / optionDelay).toInt().coerceIn(0, 4)
        return format(speaker, text.typed(fraction), optionLines(options, selected, count),
            key?.label ?: RichText(""))
    }
}

// Holds: KSP gives holdTypes(entry) = { ChatHold, HotbarScrollHold }.
@Rule fun Running<OptionDialogueEntry>.chat(who: Protagonist) = ChatHold(who)
@Rule fun Running<OptionDialogueEntry>.wheel(who: Protagonist) = HotbarScrollHold(who)

// Live values.
@Rule
fun Running<OptionDialogueEntry>.shown(who: Protagonist, context: PlayerContext) =
    ShownOptions(step, who, entry.options.indices.filter { entry.options[it].available(context) })

@Rule
fun Running<OptionDialogueEntry>.offer(who: Protagonist) =
    KeyOffer(who, by = step, preferred = null, since = startedAt, press = Confirm(who, step))

// A changed list resets the selection, as legacy does.
fun Selected?.indexIn(shown: ShownOptions): Int =
    this?.takeIf { it.among == shown.options }?.index ?: 0

@Rule
fun Running<OptionDialogueEntry>.view(
    who: Protagonist,
    speaker: RichText,        // the next three are Var fields of the entry
    text: RichText,
    duration: Duration,
    shown: ShownOptions,
    selected: Selected?,
    key: OfferedKey?,
    skipped: TypingSkipped?,
    context: PlayerContext,
) = with(configuration(OptionAuthoring.style)) {
    OptionView(
        step = step,
        who = who,
        format = format(context),
        speaker = speaker,
        text = text,
        options = shown.options.map { entry.options[it].text(context) },
        shown = shown.options,
        selected = selected.indexIn(shown),
        key = key?.key,
        typingFrom = startedAt,
        typedAt = skipped?.at ?: (startedAt + typingTime(text, duration)),
        optionDelay = optionDelay(context),
    )
}
```

`typed`, `typingTime`, and `optionLines` port legacy `asPartialFormattedMini`, `totalDuration`, and `formatOptions`.

### 5. The wheel

Only a step that uses the wheel holds it.

```kotlin
// Source: PlayerItemHeldEvent. Number keys fire it too, so it is not named "Scrolled".
@TypewriterType(id = "...")
data class HotbarSlotChanged(val protagonist: Protagonist, val from: Int, val to: Int) : CancelableEvent

val HotbarSlotChanged.distance: Int get() = loopingDistance(from, to, 8)

data class HotbarScrollHold(@Key val who: Protagonist) : Hold

@Rule fun HotbarSlotChanged.block(hold: HotbarScrollHold): Verdict = deny()

// Outcome: this handler also sees the denied event.
@Rule
fun HotbarSlotChanged.move(view: OptionView, outcome: Outcome): Selected? {
    if (view.shown.isEmpty()) return null
    val next = (view.selected + distance).mod(view.shown.size)
    return Selected(view.step, protagonist, next, view.shown)
}

// A wand that is not a step: no Outcome, so it does not run while the wheel is held.
data class HeldWand(@Key val who: Protagonist, val power: Int) : Live
@Rule fun HotbarSlotChanged.adjust(wand: HeldWand) = ...
```

### 6. The key

Keys are offers, not holds. Several can exist, so a dialogue can run beside a scene's skip key. The newest takes presses, and the other gets the key back when the newest ends. A press needs an intent event here, because the handlers do not care which key it was. The offer carries that event as `press`, so a step offers `Confirm(who, step)` and a key way out offers `LeaveAsked` ([scenes.md](scenes.md#9-the-key-way-out)).

```kotlin
enum class ConfirmationKey(val label: RichText) {
    Jump(...), Sneak(...), SwapHands(...), LeftClick(...), RightClick(...),
}

@TypewriterType(id = "...")
data class ConfirmationConfiguration(val key: ConfirmationKey = ConfirmationKey.Sneak)

// Asked for by a step or a way out (by); press is what a press emits.
data class KeyOffer(@Key val who: Protagonist, @Key val by: Identity,
    val preferred: ConfirmationKey?, val since: Instant, val press: Event) : Live

// What a camera or a lock leaves usable.
data class KeysLeft(@Key val who: Protagonist, @Key val step: Step,
    val keys: Set<ConfirmationKey>) : Live
@Rule fun CameraHold.keys() = KeysLeft(who, step, setOf(Jump, Sneak))   // scenes.md

// The one answer per player. A Hold, but not from a Running, so it is not counted in clashes.
data class OfferedKey(@Key val who: Protagonist, val key: ConfirmationKey, val press: Event) : Hold

@Rule
fun KeyOffer.offered(
    all: List<KeyOffer>,            // who is filled from the receiver, by is free
    left: List<KeysLeft>,
    config: ConfirmationConfiguration,
): OfferedKey? {
    if (this != all.maxBy { it.since }) return null           // only the newest answers
    val usable = left.fold(ConfirmationKey.entries.toSet()) { keys, l -> keys intersect l.keys }
    val key = listOfNotNull(preferred, config.key).firstOrNull { it in usable }
        ?: usable.firstOrNull() ?: return null
    return OfferedKey(who, key, press)
}

@TypewriterType(id = "...")
data class KeyPressed(val protagonist: Protagonist, val key: ConfirmationKey) : CancelableEvent

@TypewriterType(id = "...")
data class Confirm(val who: Protagonist, val step: Step) : Event

@Rule
fun KeyPressed.take(offered: OfferedKey): Verdict =
    if (offered.key == key) deny { emit(offered.press) } else pass()

// Jump cannot be cancelled, so legacy weakens jump strength. A Hold adds a restore after a crash.
data class JumpLock(@Key val who: Protagonist) : Hold
data class JumpLocked(val locked: Boolean = true)
@Rule fun OfferedKey.jumpLock() = JumpLock(who).takeIf { key == ConfirmationKey.Jump }
@Rule fun TakeSnapshot<JumpLock>.none() = JumpLocked()
@Rule fun Added<JumpLock>.lock(jump: HasJumpStrength) = jump.lock()
@Rule fun RestoreSnapshot<JumpLock>.unlock(jump: HasJumpStrength) = jump.unlock()
```

| Key | Paper source | Can deny |
| --- | --- | --- |
| Jump | `PlayerInputEvent` | No, it is not cancellable, so `JumpLock` |
| Sneak | `PlayerInputEvent`, `PlayerToggleSneakEvent` joins | Through the toggle |
| SwapHands | `PlayerSwapHandItemsEvent` | Yes |
| Left and right click | `PlayerInteractEvent` | Yes |

Paper 26.2's `handlePlayerInput` fires `PlayerInputEvent` with no game mode check, so one source may replace legacy's two key listeners.

### 7. Choosing

```kotlin
// First press finishes the typing, the next one chooses.
@Rule
fun Confirm.skipTyping(view: OptionView): TypingSkipped? =
    if (now < view.doneAt) TypingSkipped(step, who, now) else null

@Rule
suspend fun Confirm.choose(running: Running<OptionDialogueEntry>, view: OptionView) {
    if (now < view.doneAt || view.shown.isEmpty()) return
    val index = view.shown[view.selected]
    running.complete(
        links = running.entry.triggers + running.entry.options[index].triggers,   // both, as legacy
        context = running.context.with(Chosen(index + 1)),             // 1 based, as legacy
    )
}

// No options for anyone: move on, as legacy.
data class NoOptions(@Key val step: Step) : Live

@Rule
fun Running<OptionDialogueEntry>.noOptions(shown: List<ShownOptions>) =
    NoOptions(step).takeIf { shown.isNotEmpty() && shown.all { it.options.isEmpty() } }

// Chosen always goes along, here without an index.
@Rule suspend fun Added<NoOptions>.next(running: Running<OptionDialogueEntry>) =
    running.complete(context = running.context.with(Chosen(null)))
```

### 8. The whole run

| Moment | What runs | Player sees |
| --- | --- | --- |
| Step starts | Derives give `ChatHold`, `HotbarScrollHold`, `KeyOffer`, `OfferedKey`, `OptionView`. `Added<V>.draw` | Dark history and the screen |
| Typing | `Animating` exists, so `animate` runs each tick | Text types, then options appear one by one |
| Typing done | `Animating` is gone, `keep` runs each second | Screen stays |
| Friend sends a message | `block` denies, `record` keeps it | Nothing yet |
| Scroll | `block` denies, `move` writes `Selected`, the view derive reruns, `Changed<V>.draw` | Slot stays, selection moves |
| Press | `take` emits `Confirm`, `choose` commits, then fires links | |
| Next dialogue in grace | Same `ChatHold` keys, so no `Removed`; its view draws | New screen, no flicker |
| Nothing follows | Grace ends, `Removed<ChatHold>.restore` | Chat back, with the friend's message |

## When things go differently

| Case | Result | Why |
| --- | --- | --- |
| Wand scroll during a spoken dialogue | Wand works | Spoken has no `wheel` derive, so `block` never runs |
| Wand scroll during an option dialogue | Selection moves, wand does not | `block` denies, so `adjust` does not run |
| Wand as a step that holds the wheel | Normal clash with the dialogue | Both return `HotbarScrollHold` |
| Right click while the key is Sneak | Normal click | `offered.key == key` is false |
| Scene skip plus dialogue | Both run, newest takes presses | `KeyOffer` is `Live`, and `offered` picks the newest |
| Camera starts during a dialogue | Key moves to Jump or Sneak, hint redraws | `KeysLeft` reruns `offered`; `key` is a parameter of `view` |
| An option becomes unavailable | Selection back to the first | `among` differs in `indexIn` |
| Press after the step ended | Nothing | The `Step` finds no `Running`, so the handler is skipped |
| Two presses at once | First one chooses | The `CompleteStep` guard refuses the second |
| Two scrolls in one tick | One notch lost | `Selected` is written at tick end |
| Hold that wrote and blocked nothing ends | Chat redrawn anyway, looks the same | `restore` does not check, on purpose: no tracking |
| Dialogue with no animation | Redrawn once a second only | `doneAt` is in the past, so no `Animating` |

## The other kinds

| Kind | Holds | Key offer | Ends by |
| --- | --- | --- | --- |
| Spoken | `ChatHold` | Yes | `Confirm` |
| Option | `ChatHold`, `HotbarScrollHold` | Yes | `Confirm` |
| Action bar | `ActionBarHold` | Yes | `Confirm` |
| Timed | `ChatHold` | Only while skippable | Timer or `Confirm` |
| Input | `ChatHold`, `TypedInput` | No | Valid text |
| Message | None | No | At once |

```kotlin
// Timed: legacy holds a confirmation only while canSkip. An offer follows the same formula.
@Rule
fun Running<TimedDialogueEntry>.offer(who: Protagonist, canSkip: Boolean) =
    KeyOffer(who, by = step, preferred = null, since = startedAt, press = Confirm(who, step)).takeIf { canSkip }

// Input: one holder, so no routing is needed. Raw event, hold, and a handler on the raw event.
data class TypedInput(@Key val who: Protagonist) : Hold
@Rule fun PlayerChat.block(hold: TypedInput): Verdict = deny()
```

## What this removes

| Legacy | Now |
| --- | --- |
| `Confirmations`, its two stacks, `rebind` | The `offered` derive reruns by itself |
| `"no-index"` prefix, `ResendTokenRegistry` | `sendPacket` skips the wire handler |
| `startBlockingMessages`, `stopBlocking` | `ChatHold` exists or not |
| Jump modifier left behind by a crash | `RestoreSnapshot<JumpLock>` |
| `PlayerSession`'s single interaction slot | Any number of steps; only the same Hold type clashes |

## Not proven

Nothing compiled or ran. The key table comes from Paper 26.2 jar classes; spectator input was not run in game.

- **`now` in a derive body.** The docs promise a timer recheck for formulas. A derive and its rate are assumed.
- **Generic handlers over a `Live` interface** (`<V : DialogueView>`). Precedents use events and `Elapsed`.
- **One view per player.** `view: OptionView` has a free `step` key. One run only because `ChatHold` clashes.
- **Order at start.** The view may draw just before the Hold starts blocking.
- **`context.with(...)` and a configuration type as a derive parameter.** Both are new forms.
- **`ProtagonistJoined` as the creator of a `Runtime`.** No precedent, and its close is assumed.
- **Cost.** Every chat packet turns into `RichText` for the history, and `batches` needs a size estimate from text.
- **Several players in one dialogue** has settled behaviour (who is in it, who picks, who `protagonist` is) and no design yet: [interactions.md](interactions.md#several-players-in-one-interaction). The code above is for one player.
- **Not drawn.** Speaker sound, darkening of `RichText`, Bedrock forms (a candidate to leave out of the alpha).
