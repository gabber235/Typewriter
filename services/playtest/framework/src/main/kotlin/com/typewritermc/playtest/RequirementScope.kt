package com.typewritermc.playtest

import com.typewritermc.playtest.wire.variantName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import skirout.harness.v1.wire.InputStep
import skirout.harness.v1.wire.KeyboardKey
import kotlin.time.Duration
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/** A key as a step names it: `E`, `LEFT_SHIFT`. */
private val KeyboardKey.said: String get() = variantName(KeyboardKey.typeDescriptor, this).uppercase()

/** A mouse button. */
enum class Button(
    internal val number: Int,
) {
    LEFT(1),
    MIDDLE(2),
    RIGHT(3),
}

/**
 * What a requirement's body sees during one attempt: its leased [players], the Paper [probe], the
 * players' hands, and [eventually] for every check. Every window counts what the players perceive after
 * the latest stimulus: a probe call, an input, a quit or a rejoin. Every position counts from the middle
 * of the attempt's region, where the players stand when the body starts: `BlockPos(0, 101, 2)` is two
 * blocks south of it, whichever part of the world the region lies in.
 */
class RequirementScope internal constructor(
    internal val attempt: Attempt,
) {
    /** The players the attempt claimed, in a fixed order: `val (member, partner, outsider) = players`. */
    val players: List<GamePlayer> = attempt.players

    /** The attempt's only player, for requirements that lease one. */
    val player: GamePlayer get() = players.single()

    /** Arrangements and stimuli that run inside Paper. */
    val probe: Probe = Probe(attempt)

    /**
     * The content the requirement declared, as this attempt wrote it, in declaration order: `content.single().change()`
     * writes its changed form, and `remove()` takes it away, each returning once the game runs it.
     */
    val content: List<LiveContent> get() = attempt.content

    /** Opens the chat with its key when it is closed and types [text] one character per client tick, as a person types. */
    suspend fun GamePlayer.typeInChat(text: String) = input("types \"$text\" in chat", InputStep.createTypeInChat(text = text))

    /** Presses and releases [key]. */
    suspend fun GamePlayer.press(key: KeyboardKey) = input("presses ${key.said}", keyStep(key, down = true), keyStep(key, down = false))

    /** Holds [key] down for [ticks] client ticks. */
    suspend fun GamePlayer.hold(
        key: KeyboardKey,
        ticks: Ticks,
    ) = input("holds ${key.said} for ${ticks.count} ticks", keyStep(key, down = true), waitStep(ticks), keyStep(key, down = false))

    /** Presses and releases [button]. */
    suspend fun GamePlayer.click(button: Button) =
        input("clicks $button", buttonStep(button, down = true), buttonStep(button, down = false))

    /** Holds [button] down for [ticks] client ticks. */
    suspend fun GamePlayer.hold(
        button: Button,
        ticks: Ticks,
    ) = input(
        "holds $button for ${ticks.count} ticks",
        buttonStep(button, down = true),
        waitStep(ticks),
        buttonStep(button, down = false),
    )

    /** Turns the mouse wheel by [notches]; negative scrolls down, toward the next hotbar slot. */
    suspend fun GamePlayer.scroll(notches: Int) = input("scrolls $notches notches", InputStep.createScroll(amount = notches))

    /** Turns the view with the mouse until the crosshair rests on [entity]; fails when it lands elsewhere. */
    suspend fun GamePlayer.aimAt(entity: EntityRef) =
        input("aims at entity ${entity.uuid}", InputStep.createAimAtEntity(entity = entity.uuid.toString()))

    /** Turns the view with the mouse until the crosshair rests on [block]; fails when it lands elsewhere. */
    suspend fun GamePlayer.aimAt(block: BlockRef) =
        input("aims at block ${block.at}", InputStep.createAimAtBlock(block = attempt.region.world(block.at)))

    /** Moves the pointer over the open screen's slot for the player's inventory [slot] and clicks it. */
    suspend fun GamePlayer.clickInventorySlot(slot: Int) =
        input(
            "clicks inventory slot $slot",
            InputStep.createPointAtSlot(slot = slot),
            buttonStep(Button.LEFT, down = true),
            buttonStep(Button.LEFT, down = false),
        )

    /**
     * Faces [x], [z] and holds the forward key until the player stands within half a block of it, or
     * [limit] client ticks passed.
     */
    suspend fun GamePlayer.walkTo(
        x: Double,
        z: Double,
        limit: Ticks = 80.ticks,
    ) = input(
        "walks to $x, $z",
        InputStep.createWalkTo(x = attempt.region.worldX(x), z = attempt.region.worldZ(z), maxTicks = limit.count),
    )

    /**
     * The player leaves Paper the way a person quits, through the pause menu, and returns once Paper saw
     * it leave. It stays the attempt's player, away until [rejoin]: the other players' windows decide as
     * usual, and a window or input of it is refused meanwhile. Its client crashing while away still fails
     * the attempt with [ClientLost].
     */
    suspend fun GamePlayer.quit() = attempt.quit(this)

    /**
     * The player, away since its [quit], joins the same Paper again and returns once its client is in the
     * world and holds what Paper sends it. Nothing wipes it: it is where Paper kept it, with what Paper
     * kept for it, in the attempt's region.
     */
    suspend fun GamePlayer.rejoin() = attempt.rejoin(this)

    private suspend fun GamePlayer.input(
        says: String,
        vararg steps: InputStep,
    ) = attempt.input(this, steps.toList(), says)

    private fun keyStep(
        key: KeyboardKey,
        down: Boolean,
    ): InputStep = InputStep.createKey(key = key, down = down)

    private fun buttonStep(
        button: Button,
        down: Boolean,
    ): InputStep = InputStep.createButton(button = button.number, down = down)

    private fun waitStep(ticks: Ticks): InputStep = InputStep.createWait(ticks = ticks.count)

    /**
     * Passes once every positive check of [checks] held: a record a checked player's client sent after the
     * latest stimulus shows its fact. It first judges the records already received, then each new one as
     * it arrives. A never check fails the window at the first record after the stimulus that shows its
     * fact; once every positive check held, it is judged up to the record covering a marker Paper sends its
     * player then, so a record Paper sent before still counts. Fails with [WindowMissed] once [timeout] of wall clock
     * ran out with a positive check not held, and with [ClientLost] as soon as a player's client is lost.
     * A window that checks a player away since its [quit] is refused.
     */
    suspend fun eventually(
        timeout: Duration,
        checks: WindowChecks.() -> Unit,
    ) {
        attempt.called()
        val at = attempt.requirementLine(Throwable().stackTrace)
        val anchors =
            attempt.anchors
                ?: throw RequirementRefused("eventually needs a stimulus before it; it counts what the players perceive after the last one")
        val declared = WindowChecks().apply(checks)
        // A player away since its quit sends no record, so a window on it could never decide.
        (declared.checks + declared.nevers).map { it.player }.distinct().forEach { attempt.onPaper(it, "a window checks it") }
        val rules = Window(anchors, declared)
        val opened = System.currentTimeMillis()
        val deadline = TimeSource.Monotonic.markNow() + timeout
        var verdict: Window.Verdict = Window.Verdict.Open
        try {
            attempt.timeline.forEach { if (verdict.undecided) verdict = rules.judge(it) }
            if (verdict.undecided) {
                // The default dispatcher keeps wall clock, while a test's own dispatcher may skip time ahead.
                verdict = withContext(Dispatchers.Default) { rules.judgeUntilDecided(verdict, deadline) } ?: rules.timedOut(timeout)
            }
        } finally {
            attempt.took(opened, says(timeout, verdict, declared))
        }
        val missed = verdict as? Window.Verdict.Missed ?: return run { attempt.proved = true }
        throw attempt.observed(WindowMissed(missed.report, at))
    }

    /** The window's step: how it ended and its checks. */
    private fun says(
        timeout: Duration,
        verdict: Window.Verdict,
        declared: WindowChecks,
    ): String {
        val how =
            when (verdict) {
                Window.Verdict.Passed -> "held"
                is Window.Verdict.Missed -> "missed"
                Window.Verdict.Open, is Window.Verdict.Held -> "ended by a failure"
            }
        val checks =
            declared.checks.map { "${it.player.name} sees ${it.fact.description}" } +
                declared.nevers.map { "${it.player.name} never sees ${it.fact.description}" }
        return "eventually within $timeout $how: ${checks.joinToString()}"
    }

    /**
     * Judges each new event, from [verdict] on, until the window decides; null once [deadline] passed
     * first. Once every positive check held, it reads the record covering a marker Paper sends each never
     * player, so the never checks see every record Paper sent before. A lost client fails the attempt at
     * once.
     */
    private suspend fun Window.judgeUntilDecided(
        verdict: Window.Verdict,
        deadline: TimeMark,
    ): Window.Verdict? {
        var now = verdict
        var marked = false
        while (now.undecided) {
            val held = now as? Window.Verdict.Held
            if (held != null && !marked) {
                marked = true
                now = confirm(withTimeoutOrNull(-deadline.elapsedNow()) { attempt.covers(held.players) } ?: return null)
                continue
            }
            val event = attempt.nextEvent(-deadline.elapsedNow()) ?: return null
            if (event is Attempt.Event.Failed) throw attempt.observed(event.failure)
            now = judge(event)
        }
        return now
    }

    private val Window.Verdict.undecided: Boolean
        get() = this == Window.Verdict.Open || this is Window.Verdict.Held

    private fun Window.judge(event: Attempt.Event): Window.Verdict =
        when (event) {
            is Attempt.Event.Perceived -> perceived(event.player, event.perception)
            is Attempt.Event.Failed -> Window.Verdict.Open
        }
}

/** The checks one window declares: [checks] must hold in it, [nevers] must not. */
class WindowChecks internal constructor(
    checks: List<Check> = listOf(),
    nevers: List<Check> = listOf(),
) {
    internal val checks = checks.toMutableList()
    internal val nevers = nevers.toMutableList()

    /** The player perceives [fact] in some record after the stimulus. */
    infix fun GamePlayer.sees(fact: Perceivable) {
        checks += Check(this, fact)
    }

    /**
     * The player perceives a fact in no record after the stimulus, up to the record covering a marker
     * Paper sends it once every positive check held: `outsider.never sees anyChat()`. The window still
     * needs a positive check.
     */
    val GamePlayer.never: Absence get() = Absence(this, nevers)
}

/** A player that must not perceive a fact in a window; see [WindowChecks.never]. */
class Absence internal constructor(
    private val player: GamePlayer,
    private val nevers: MutableList<Check>,
) {
    /** The player perceives [fact] in no record of the window. */
    infix fun sees(fact: Perceivable) {
        nevers += Check(player, fact)
    }
}
