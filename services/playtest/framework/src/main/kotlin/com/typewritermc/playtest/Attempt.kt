package com.typewritermc.playtest

import build.skir.reflection.EnumDescriptor
import build.skir.reflection.EnumWrapperVariant
import build.skir.reflection.StructDescriptor
import build.skir.reflection.StructField
import build.skir.reflection.TypeDescriptor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import skirout.harness.v1.test_run.Artifact
import skirout.harness.v1.test_run.ArtifactKind
import skirout.harness.v1.test_run.Step
import skirout.harness.v1.test_run.WindowEnd
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.InputStep
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.Perception
import skirout.harness.v1.wire.PlayerAction
import skirout.harness.v1.wire.ProbeAction
import skirout.harness.v1.wire.Region
import skirout.harness.v1.wire.StateKind
import skirout.harness.v1.wire.WorldAction
import java.nio.file.Path
import kotlin.reflect.KClass
import kotlin.time.Duration.Companion.minutes

/**
 * What an attempt asks of the pool it runs in. [PoolSession] answers over its connection to the pool;
 * the framework's own tests answer without one.
 */
internal interface AttemptPool {
    fun send(message: Message)

    fun nextBarrier(): Int

    /** Paper runs [action] for [players]; returns, once each of their clients holds its effect, the tick after which it ran. */
    suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    ): Int

    /** The kinds of state [player] carries a mark of, as Paper sees them. */
    suspend fun query(player: GamePlayer): List<StateKind>

    /** The ticks of [players] wait from now until a plugin on Paper reports [fact]; returns at once. */
    suspend fun expect(
        players: List<GamePlayer>,
        fact: String,
    )

    /** The change the attempt of [players] expected as [fact] took effect on Paper, as the attempt saw it. */
    suspend fun report(
        players: List<GamePlayer>,
        fact: String,
    )

    /**
     * Returns once the work plugins count for [players] is quiet, measured as a settle measures it, while the attempt
     * runs on; work still not quiet 20 ticks in arrives as hung work of its player before this returns.
     */
    suspend fun quiet(players: List<GamePlayer>)

    /**
     * Returns once the engine on the Paper of [players] has no source of the event class [event] open, without holding
     * a tick; null then, or the engine's report naming each source still open and its keys once its close limit passed.
     */
    suspend fun sourcesClosed(
        players: List<GamePlayer>,
        event: String,
    ): String?

    /** Kills and boots again the own Paper of [attempt], which runs [submission]; returns the new Paper's tick after which every player is back. */
    suspend fun restart(
        attempt: Attempt,
        submission: SubmissionId,
    ): Int

    /** [player]'s client runs [steps]; returns the tick after which their first event reached the client. */
    suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
    ): Int

    /** [player]'s client leaves its Paper as a person quits; returns, once Paper saw the player leave, the tick after which it left. */
    suspend fun quit(player: GamePlayer): Int

    /** [player]'s client joins its Paper again; returns, once it holds what Paper sends it, the tick after which it is back. */
    suspend fun rejoin(player: GamePlayer): Int

    /** [player]'s client draws the frame it holds now and writes it as a PNG to [png]. */
    suspend fun capture(
        player: GamePlayer,
        png: Path,
    )

    /** [player]'s client records a clip from the next tick on and writes it as an mp4 to [mp4]. */
    suspend fun startClip(
        player: GamePlayer,
        mp4: Path,
    ): Answer.ClipStarted

    /** [player]'s client finishes its clip. */
    suspend fun stopClip(player: GamePlayer): Answer.ClipWritten
}

/**
 * What the pool leased to the attempt of [submission]: its [players], its [region] and the Paper named [paper] it runs
 * on, whose Typewriter engine ran the publication [applied] when the lease began (null before its first).
 */
internal class AttemptLease(
    val submission: SubmissionId,
    val players: List<GamePlayer>,
    val region: Region,
    val paper: String,
    val applied: AppliedPublication? = null,
)

/** The Typewriter engine on a Paper applied [publication] after its tick [tick] ended, so it runs from the next tick on. */
internal data class AppliedPublication(
    val publication: String,
    val tick: Int,
)

/**
 * One attempt of one requirement while it holds its [lease]: the players' perception streams in arrival
 * order, kept whole as the attempt's timeline, and the pool it talks to. Positions
 * the requirement names count from the middle of the attempt's [region]; the attempt turns them into
 * world positions on the way out and turns what the players perceive back on the way in. It runs on
 * the Paper named [paper]. The requirement's code is in [requirementCode]; with [restartsPaper] it may
 * restart its Paper.
 */
internal class Attempt(
    private val session: AttemptPool,
    private val lease: AttemptLease,
    private val requirementCode: RequirementCode,
    private val restartsPaper: Boolean,
) {
    val submission: SubmissionId get() = lease.submission
    val players: List<GamePlayer> get() = lease.players
    val region: Region get() = lease.region
    val paper: String get() = lease.paper
    private val appliedNow = MutableStateFlow(lease.applied)

    /** The publication the Typewriter engine on this attempt's Paper runs now, as the pool last told; null before its first. */
    val applied: StateFlow<AppliedPublication?> = appliedNow.asStateFlow()

    /** The Typewriter engine on this attempt's Paper applied [publication] after its tick [tick] ended. */
    fun applied(
        publication: String,
        tick: Int,
    ) {
        appliedNow.value = AppliedPublication(publication, tick)
    }

    /** One event of a leased player's stream. */
    sealed interface Event {
        val player: GamePlayer

        data class Perceived(
            override val player: GamePlayer,
            val perception: Perception,
        ) : Event

        data class Barrier(
            override val player: GamePlayer,
            val id: Int,
        ) : Event

        /**
         * The attempt fails because of [player], wherever the body waits: its counted work hung
         * ([WorkHung]) or failed ([WorkFailed]), its client or Paper was lost ([ClientLost], [PaperLost]), or its lease ran out
         * ([LeaseExpired]).
         */
        data class Failed(
            override val player: GamePlayer,
            val failure: AssertionError,
        ) : Event
    }

    private val incoming = Channel<Event>(Channel.UNLIMITED)
    private val received = mutableListOf<Event>()
    private val lost = CompletableDeferred<AssertionError>()
    private val thrown = mutableSetOf<AssertionError>()
    private val taken = mutableListOf<Step>()

    /** The players who quit and have not rejoined: no window, input or frame can reach their clients. */
    private val away = mutableSetOf<GamePlayer>()

    /** Every event the body has taken so far, in arrival order. */
    val timeline: List<Event> get() = received

    /** What the body did so far, in order, each with its wall clock start and duration. */
    val steps: List<Step> get() = taken

    private val ended = mutableListOf<WindowEnd>()

    /** Every window the body waited in so far, in order, each with the tick it held at. */
    val windows: List<WindowEnd> get() = ended

    /** A window of the body ended as [end] says. */
    fun windowEnded(end: WindowEnd) {
        ended += end
    }

    /**
     * Whether the body met work reported hung or a lost client or Paper: neither holds back a tick, so
     * from then on the tick a window holds at measures wall clock.
     */
    val metWallClock: Boolean
        get() = received.any { it is Event.Failed && (it.failure is WorkHung || it.failure is ClientLost || it.failure is PaperLost) }

    /** The requirement's own frame that last called into the attempt, while it was still on the stack. */
    private var calledFrom: StackTraceElement? = null

    /**
     * Notes the requirement's frame that calls into the attempt now. A failure that ends a suspended call
     * carries only the framework's frames, so [located] puts this one first.
     */
    fun called() {
        Throwable().stackTrace.firstOrNull(requirementCode::owns)?.let { calledFrom = it }
    }

    /** [failure], with the requirement's line it failed at first in its stack trace when the trace lost it. */
    fun located(failure: Throwable): Throwable {
        val frame = calledFrom
        if (frame != null && failure.stackTrace.none(requirementCode::owns)) failure.stackTrace = arrayOf(frame) + failure.stackTrace
        return failure
    }

    /**
     * Whether the body made a positive check: a window whose checks held, a state check of the test kit,
     * or an outcome the framework observed and threw into it ([observed]). A captured frame is evidence for
     * review and never a check.
     */
    var proved = false

    /**
     * [failure], an outcome the framework observed (a missed window, hung work, a lost client or Paper),
     * as it reaches the body: a body that expects it and catches it has made a positive check.
     */
    fun observed(failure: AssertionError): AssertionError = failure.also { proved = true }

    /** The first content this attempt could not remove, which every later attempt would run on top of; null when none. */
    var leftLive: ContentLeftLive? = null
        private set

    /**
     * Runs [body] on the attempt; returns why it failed, or null. A body that made no positive check fails. Each of
     * [content] is written for the players and runs on the attempt's Paper before the body, and is removed, with the
     * removal running there, once the body ended, however it ended, so the players go back to the pool without it.
     * The body's own failure comes first; a failed removal fails an attempt that passed, and [leftLive] holds it.
     */
    suspend fun outcome(
        content: List<AttemptContent> = emptyList(),
        body: suspend RequirementScope.() -> Unit,
    ): Throwable? {
        val written = mutableListOf<RunningContent>()
        val failure =
            caught {
                var live: Mark? = null
                for (each in content) {
                    val wrote = each.write(players)
                    written += RunningContent(each, wrote)
                    live = running(each)
                }
                RequirementScope(this, written, live).body()
                bodyEnded(proved)
            }
        val removals =
            withContext(NonCancellable) {
                written.asReversed().mapNotNull { each ->
                    caught { each.remove().let { null } }?.let { ContentLeftLive(each.key, it) }
                }
            }
        leftLive = removals.firstOrNull()
        val first = failure ?: removals.firstOrNull() ?: return null
        (removals - first).forEach(first::addSuppressed)
        return first
    }

    /**
     * Returns once [content], as last written, runs on the attempt's Paper, with the tick it went live after. Its
     * write already happened, so only the engine's apply remains: the players' ticks wait for the fact of it from now
     * on, and the attempt reports the fact once the Typewriter engine on its Paper applies the publication the
     * content's liveness selects now, asked again at each publication the engine applies, since a later one may carry
     * the change meanwhile.
     */
    private suspend fun running(content: AttemptContent): Mark {
        val fact = "content ${content.key} runs for ${players.joinToString { it.name }}"
        expect(fact)
        var selected: String? = null
        val ran =
            withTimeoutOrNull(CONTENT_RUNS_WITHIN) {
                applied.first {
                    it != null &&
                        it.publication == content.liveness.selected().also { now -> selected = now }
                }
            }
        checkNotNull(ran) {
            "$paper still runs publication ${applied.value?.publication}, not the selected $selected, after $CONTENT_RUNS_WITHIN"
        }
        report(fact)
        ran(ran.tick)
        return Mark(ran.tick)
    }

    /** Content the attempt wrote, whose changes and removal a body makes run on the attempt's Paper before it goes on. */
    private inner class RunningContent(
        private val content: AttemptContent,
        private val written: WrittenContent,
    ) : LiveContent {
        private var removed: Mark? = null

        /** What the content is, as its declaration names it. */
        val key: String get() = content.key

        override suspend fun change(): Mark {
            written.change()
            return running(content)
        }

        override suspend fun remove(): Mark {
            removed?.let { return it }
            written.remove()
            return running(content).also { removed = it }
        }
    }

    /** What [block] returned as its failure, or what it threw. */
    private suspend fun caught(block: suspend () -> Throwable?): Throwable? =
        try {
            block()
        } catch (cancelled: CancellationException) {
            cancelled
        } catch (
            @Suppress("TooGenericExceptionCaught") failed: Throwable,
        ) {
            failed
        }

    /** The latest tick the attempt knows ran: from its stimuli, its players' records and its windows. */
    var ranUntil: Int = 0
        private set

    /** Paper ran at least up to [tick]. */
    fun ran(tick: Int) {
        ranUntil = maxOf(ranUntil, tick)
    }

    /** One step began at [atMillis] and ends now; [says] starts with its kind. */
    fun took(
        atMillis: Long,
        says: String,
    ) {
        taken += Step(atMillis = atMillis, actor = null, says = says, durationMillis = System.currentTimeMillis() - atMillis)
    }

    /** Runs [action], which the requirement called, as one step that [says] describes. */
    private suspend fun <T> step(
        says: String,
        action: suspend () -> T,
    ): T {
        called()
        val at = System.currentTimeMillis()
        try {
            return action()
        } finally {
            took(at, says)
        }
    }

    /** Hands an event of one of [players] to the attempt; called by the session's reader. */
    fun deliver(event: Event) {
        incoming.trySend(if (event is Event.Perceived) event.copy(perception = region.local(event.perception)) else event)
        // A lost client or Paper, or a lease that ran out, never answers what the body waits for.
        (event as? Event.Failed)?.failure?.takeIf { it is ClientLost || it is PaperLost || it is LeaseExpired }?.let(lost::complete)
    }

    /**
     * The attempt's Paper is back, as the session reads its answer: every record that arrived until now
     * shows the killed Paper, which the body never took while it restarted, so it is dropped; any other
     * event stays. Called by the session's reader, the stream's only writer, so what arrives later stays behind.
     */
    fun restarted() {
        generateSequence { incoming.tryReceive().getOrNull() }
            .toList()
            .filter { it !is Event.Perceived }
            .forEach { incoming.trySend(it) }
    }

    /** Ends the streams: the connection to the pool broke with [cause]. */
    fun fail(cause: Throwable) {
        incoming.close(cause)
    }

    /** The next event of any leased player, kept in the timeline. */
    suspend fun nextEvent(): Event =
        incoming.receive().also {
            received += it
            if (it is Event.Perceived) ran(it.perception.tick)
        }

    /**
     * Why the attempt fails that the body never met: failures that arrived but that no wait threw.
     * Takes every event that arrived into the timeline, as [nextEvent] takes it.
     */
    fun untakenFailures(): List<AssertionError> =
        generateSequence { incoming.tryReceive().getOrNull() }
            .toList()
            .onEach {
                received += it
                if (it is Event.Perceived) ran(it.perception.tick)
            }.filterIsInstance<Event.Failed>()
            .map { it.failure }
            .filter { it !in thrown }

    fun send(message: Message) = session.send(message)

    fun nextBarrier(): Int = session.nextBarrier()

    /** Paper runs [action] for [players] and returns once each of their clients holds its effect; the mark is the tick after which it ran. */
    suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    ): Mark =
        step("probe ${players.joinToString { it.name }}: ${action.says}") { Mark(unlessLost { session.probe(players, action) }) }
            .also { ran(it.tick) }

    /** The kinds of state [player] carries a mark of, as Paper sees them. */
    suspend fun query(player: GamePlayer): List<StateKind> = step("query ${player.name}") { unlessLost { session.query(player) } }

    /** The ticks of every player of the attempt wait from now until a plugin on Paper reports [fact]. */
    suspend fun expect(fact: String) = step("expect $fact") { unlessLost { session.expect(players, fact) } }

    /** The change the attempt expected as [fact] took effect on its Paper, as the attempt saw it; no tick waits for it any more. */
    suspend fun report(fact: String) = step("report $fact") { unlessLost { session.report(players, fact) } }

    /**
     * Returns once the counted work of every player of the attempt is quiet, its content still live; throws the first
     * failure that arrived meanwhile and no wait threw, such as work hung on the way, which then counts as taken.
     */
    suspend fun awaitQuiet() =
        step("await quiet") {
            unlessLost { session.quiet(players) }
            untakenFailures().firstOrNull()?.let { failure ->
                thrown += failure
                throw observed(failure)
            }
        }

    /**
     * Returns once the engine on the attempt's Paper has no source of [event] open; throws [SourceStillOpen] with the
     * engine's report once its close limit passed with one still open.
     */
    suspend fun awaitSourcesClosed(event: KClass<*>) =
        step("await no ${event.simpleName} source open") {
            unlessLost { session.sourcesClosed(players, event.java.name) }?.let { report -> throw SourceStillOpen(report) }
        }

    /**
     * Kills the attempt's own Paper and boots it again; the mark is the new Paper's tick after which every
     * player is back. What the players perceived before is gone from the timeline: its ticks are the
     * killed Paper's, which the new one counts again from the start.
     */
    suspend fun restart(): Mark {
        if (!restartsPaper) {
            called()
            throw RequirementRefused(
                "restartPaper needs restartsPaper = true on the requirement: a kill drops every client on a Paper, so only an attempt on a Paper of its own may restart it",
            )
        }
        players.forEach { onPaper(it, "restartPaper, as the restarted Paper waits for every player of the attempt") }
        val mark = step("restart Paper") { Mark(unlessLost { session.restart(this, submission) }) }
        received.clear()
        ranUntil = mark.tick
        return mark
    }

    /** [player]'s client runs [steps], which [says] describes; the mark is the tick after which its first event reached the client. */
    suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
        says: String,
    ): Mark {
        onPaper(player, "an input")
        return step("input ${player.name} $says") { Mark(unlessLost { session.input(player, steps) }) }.also { ran(it.tick) }
    }

    /**
     * [player]'s client leaves its Paper as a person quits and stays away until [rejoin]; the mark is the
     * tick after which Paper saw it leave. It stays the attempt's player meanwhile.
     */
    suspend fun quit(player: GamePlayer): Mark {
        if (player in away) {
            called()
            throw RequirementRefused("${player.name} already quit; rejoin it before it quits again")
        }
        // The client leaves even when no answer comes, so nothing may wait for it from here on.
        away += player
        return step("quit ${player.name}") { Mark(unlessLost { session.quit(player) }) }.also { ran(it.tick) }
    }

    /** [player], away since its [quit], joins its Paper again; the mark is the tick after which its client is back. */
    suspend fun rejoin(player: GamePlayer): Mark {
        if (player !in away) {
            called()
            throw RequirementRefused("${player.name} is on Paper; only a player who quit can rejoin")
        }
        val mark = step("rejoin ${player.name}") { Mark(unlessLost { session.rejoin(player) }) }
        away -= player
        ran(mark.tick)
        return mark
    }

    /** The attempt's players on Paper: every one but those away since their [quit]. */
    val present: List<GamePlayer> get() = players.filter { it !in away }

    /** Refuses [use] of [player], which needs its client on Paper, while it is away since its [quit]. */
    fun onPaper(
        player: GamePlayer,
        use: String,
    ) {
        if (player !in away) return
        called()
        throw RequirementRefused("${player.name} quit and is not on Paper; rejoin it before $use")
    }

    /** Where the attempt keeps the frames it writes; the session sets it once the attempt holds its lease. */
    lateinit var evidence: Evidence

    /**
     * [player]'s frame, as the client holds it now, kept in the attempt's evidence as `<name>.png` for a
     * reviewer to see. It decides nothing.
     */
    suspend fun capture(
        player: GamePlayer,
        name: String,
    ) {
        val at = System.currentTimeMillis()
        called()
        onPaper(player, "its frame is captured")
        val png = evidence.file("$name.png")
        unlessLost { session.capture(player, png) }
        evidence.artifacts += Artifact(kind = ArtifactKind.SCREENSHOT, path = png.fileName.toString())
        took(at, "frame $name of ${player.name} captured")
    }

    private val clips = linkedMapOf<GamePlayer, String>()

    /**
     * Every player's client records a clip from the next tick on, into the evidence as
     * `clips/<player><suffix>.mp4`; returns why one did not start, a lost client included, or null.
     */
    suspend fun startClips(suffix: String): Throwable? {
        for (player in players) {
            val clip = "clips/${player.name}$suffix.mp4"
            val answer =
                try {
                    unlessLost { session.startClip(player, evidence.file(clip)) }
                } catch (lost: AssertionError) {
                    return lost
                }
            answer.failure?.let { return ClipFailed("${player.name}'s clip did not start: $it") }
            clips[player] = clip
        }
        return null
    }

    /**
     * Each client that records a clip finishes it, and the clip joins the evidence unless no tick ran
     * while it recorded; returns why one could not be written, or null. Once a client of the attempt is
     * lost no clip is asked for: the loss is the attempt's own to report or expect, and a lost client
     * answers nothing.
     */
    suspend fun stopClips(): Throwable? {
        var failed: Throwable? = null
        for ((player, clip) in clips) {
            val written =
                try {
                    unlessLost { session.stopClip(player) }
                } catch (_: AssertionError) {
                    break
                }
            val failure = written.failure
            when {
                failure != null -> failed = failed ?: ClipFailed("${player.name}'s clip was not written: $failure")
                written.frames > 0 -> evidence.artifacts += Artifact(kind = ArtifactKind.CLIP, path = clip)
            }
        }
        clips.clear()
        return failed
    }

    /** The answer of [call], unless a client or the Paper of the attempt is lost first: neither answers then. */
    private suspend fun <T> unlessLost(call: suspend () -> T): T =
        coroutineScope {
            val answer = async { call() }
            select {
                answer.onAwait { it }
                lost.onAwait { failure ->
                    answer.cancel()
                    thrown += failure
                    throw observed(failure)
                }
            }
        }

    /** The first frame of [trace] in the requirement's own code, as `File.kt:line`. */
    fun requirementLine(trace: Array<StackTraceElement>): String? = requirementCode.line(trace)
}

/** A probe action as a step names it: `Chat[text=Hello]`. */
private val ProbeAction.says: String
    get() =
        when (this) {
            is ProbeAction.OnPlayerWrapper -> said(PlayerAction.typeDescriptor, value)
            is ProbeAction.OnWorldWrapper -> said(WorldAction.typeDescriptor, value)
            else -> "$kind"
        }

/** [value], a variant of the enum [descriptor] describes, as a step names it: the variant, then its fields. */
private fun <E> said(
    descriptor: EnumDescriptor.Reflective<E>,
    value: E,
): String {
    val variant = descriptor.getVariant(value)
    if (variant !is EnumWrapperVariant.Reflective<E, *>) {
        return variant.name.split('_').joinToString("") { it.replaceFirstChar(Char::uppercase) } +
            "[]"
    }
    return said(variant.type, variant.get(value))
}

/** [value] of [type] as a step names it: a struct as `Name[field=value, ...]`, anything else as itself. */
@Suppress("UNCHECKED_CAST")
private fun said(
    type: TypeDescriptor.Reflective<*>,
    value: Any?,
): String {
    val struct = type as? StructDescriptor.Reflective<Any?, *> ?: return value.toString()
    return struct.fields.joinToString(", ", "${struct.name}[", "]") { field ->
        val name =
            field.name
                .split('_')
                .mapIndexed { index, part ->
                    if (index ==
                        0
                    ) {
                        part
                    } else {
                        part.replaceFirstChar(Char::uppercase)
                    }
                }.joinToString("")
        "$name=${said(field.type, (field as StructField.Reflective<Any?, *, *>).get(value))}"
    }
}

/** How long content may take to run on an attempt's Paper after its write, publication and the engine's apply included. */
private val CONTENT_RUNS_WITHIN = 1.minutes
