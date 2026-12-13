package com.typewritermc.playtest

import build.skir.reflection.EnumDescriptor
import build.skir.reflection.EnumWrapperVariant
import build.skir.reflection.StructDescriptor
import build.skir.reflection.StructField
import build.skir.reflection.TypeDescriptor
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.selects.onTimeout
import kotlinx.coroutines.selects.select
import kotlinx.coroutines.withContext
import skirout.harness.v1.test_run.Step
import skirout.harness.v1.wire.InputStep
import skirout.harness.v1.wire.Perception
import skirout.harness.v1.wire.PlayerAction
import skirout.harness.v1.wire.ProbeAction
import skirout.harness.v1.wire.Region
import skirout.harness.v1.wire.WorldAction
import java.util.concurrent.ConcurrentHashMap
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

/**
 * What an attempt asks of the pool it runs in. [PoolSession] answers over its connection to the pool;
 * the framework's own tests answer without one.
 */
internal interface AttemptPool {
    /** Paper runs [action] for [players]; returns once Paper sent their clients all it caused. */
    suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    )

    /**
     * Paper sends [player]'s client a marker on the game connection once it sent it all it holds for it,
     * and the client sends a record covering everything it handled before the marker; returns that record's
     * sequence number. Every record with a larger one shows only what came after the marker.
     */
    suspend fun anchor(player: GamePlayer): Long

    /**
     * [player]'s client runs [steps]; returns, once the last one ran, the sequence number of the last
     * record it sent before the first one ran.
     */
    suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
    ): Long

    /** [player]'s client leaves Paper as a person quits; returns once Paper saw the player leave. */
    suspend fun quit(player: GamePlayer)

    /** [player]'s client joins Paper again; returns once it is in the world and Paper sent it all it holds for it. */
    suspend fun rejoin(player: GamePlayer)
}

/** What the pool leased to the attempt of [submission]: its [players] and its [region]. */
internal class AttemptLease(
    val submission: SubmissionId,
    val players: List<GamePlayer>,
    val region: Region,
)

/**
 * One attempt of one requirement while it holds its [lease]: the players' perception records in arrival
 * order, kept whole as the attempt's timeline, the anchor of the latest stimulus, and the pool it talks
 * to. Positions the requirement names count from the middle of the attempt's [region]; the attempt turns
 * them into world positions on the way out and turns what the players perceive back on the way in. The
 * requirement's code is in [requirementCode]. Each answer the game owes a step comes within [answerLimit], or the
 * step fails with [StepUnanswered].
 */
internal class Attempt(
    private val session: AttemptPool,
    private val lease: AttemptLease,
    private val requirementCode: RequirementCode,
    private val answerLimit: Duration = ANSWER_LIMIT,
) {
    val players: List<GamePlayer> get() = lease.players
    val region: Region get() = lease.region

    /** One event of a leased player's stream. */
    sealed interface Event {
        val player: GamePlayer

        data class Perceived(
            override val player: GamePlayer,
            val perception: Perception,
        ) : Event

        /** The attempt fails because of [player], wherever the body waits: its client was lost ([ClientLost]). */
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

    /** The players who quit and have not rejoined: no window or input can reach their clients. */
    private val away = mutableSetOf<GamePlayer>()

    /** Per player, the number of the latest record its client sent; the session's reader writes it. */
    private val lastSent = ConcurrentHashMap<GamePlayer, Long>()

    /** The step the body runs now, which a step left unanswered names. */
    private var stepping: String? = null

    /** Every event the body has taken so far, in arrival order. */
    val timeline: List<Event> get() = received

    /** What the body did so far, in order, each with its wall clock start and duration. */
    val steps: List<Step> get() = taken

    /**
     * Per player on Paper, the sequence number of the record answering the marker Paper sent it before
     * the latest stimulus, or for an input's own player the last record sent before its first step; null
     * before the first stimulus. A window counts only the records after it.
     */
    var anchors: Map<GamePlayer, Long>? = null
        private set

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
     * Whether the body made a positive check: a window whose checks held, or an outcome the framework
     * observed and threw into it ([observed]).
     */
    var proved = false

    /**
     * [failure], an outcome the framework observed (a missed window, a lost client), as it reaches the
     * body: a body that expects it and catches it has made a positive check.
     */
    fun observed(failure: AssertionError): AssertionError = failure.also { proved = true }

    /** The first content this attempt could not remove, which every later attempt would run on top of; null when none. */
    var leftLive: ContentLeftLive? = null
        private set

    /** The content this attempt wrote, in the order it was written, which the body may change or remove. */
    var content: List<LiveContent> = emptyList()
        private set

    /**
     * Runs [body] on the attempt; returns why it failed, or null. A body that made no positive check fails. Each of
     * [content] is written for the players before the body, in order, and removed once the body ended, however it
     * ended, the last written first, so the players go back to the pool without it; content the body removed stays
     * removed. A write that fails fails the
     * attempt with its cause before the body runs; a write that could not take back what it wrote throws
     * [ContentLeftLive], which [leftLive] holds too. The body's own failure comes first; a failed removal fails an
     * attempt that passed, and [leftLive] holds it.
     */
    suspend fun outcome(
        content: List<AttemptContent> = emptyList(),
        body: suspend RequirementScope.() -> Unit,
    ): Throwable? {
        val written = mutableListOf<LiveContent>()
        this.content = written
        val failure =
            caught {
                for (each in content) {
                    written +=
                        LiveContent(
                            each.key,
                            step("write content ${each.key}") { each.write(players) },
                        ) { says, action -> step(says, action) }
                }
                RequirementScope(this).body()
                bodyEnded(proved)
            }
        // A cancelled body still removes its content, so no later attempt runs on top of it.
        val removals =
            withContext(NonCancellable) {
                written.asReversed().mapNotNull { each ->
                    caught { each.remove().let { null } }?.let { ContentLeftLive(each.key, it) }
                }
            }
        leftLive = failure as? ContentLeftLive ?: removals.firstOrNull()
        val first = failure ?: removals.firstOrNull() ?: return null
        (removals - first).forEach(first::addSuppressed)
        return first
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
        stepping = says
        try {
            return action()
        } finally {
            stepping = null
            took(at, says)
        }
    }

    /** Hands an event of one of [players] to the attempt; called by the session's reader. */
    fun deliver(event: Event) {
        if (event is Event.Perceived) lastSent.merge(event.player, event.perception.sequence, ::maxOf)
        incoming.trySend(if (event is Event.Perceived) event.copy(perception = region.local(event.perception)) else event)
        // A lost client never answers what the body waits for.
        (event as? Event.Failed)?.failure?.let(lost::complete)
    }

    /** Ends the streams: the connection to the pool broke with [cause]. */
    fun fail(cause: Throwable) {
        incoming.close(cause)
    }

    /**
     * The next event of any leased player, kept in the timeline, or null once [timeout] ran out first. An
     * event that arrives as the time runs out stays for the next call: the receive and the timeout are
     * one choice.
     */
    @OptIn(ExperimentalCoroutinesApi::class)
    suspend fun nextEvent(timeout: Duration): Event? =
        select {
            incoming.onReceive { it }
            onTimeout(timeout) { null }
        }?.also { received += it }

    /**
     * Why the attempt fails that the body never met: failures that arrived but that no wait threw.
     * Takes every event that arrived into the timeline; for after the body ended.
     */
    fun untakenFailures(): List<AssertionError> =
        generateSequence { incoming.tryReceive().getOrNull() }
            .toList()
            .also { received += it }
            .filterIsInstance<Event.Failed>()
            .map { it.failure }
            .filter { it !in thrown }

    /** Paper runs [action] for [players] and returns once it sent their clients all it caused; it is the latest stimulus. */
    suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    ) = step("probe ${players.joinToString { it.name }}: ${action.says}") {
        unlessLost("the anchors of ${present.names}") { anchor(present) }
        unlessLost("Paper to run the probe") { session.probe(players, action) }
    }

    /** [player]'s client runs [steps], which [says] describes; it is the latest stimulus from its first step on. */
    suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
        says: String,
    ) {
        onPaper(player, "an input")
        step("input ${player.name} $says") {
            // Its own anchor comes first too, so what Paper sent before shows in records up to the input's sequence.
            val before = unlessLost("the anchors of ${present.names}") { anchor(present) }
            anchors = before + (player to unlessLost("${player.name}'s client to run the input") { session.input(player, steps) })
        }
    }

    /**
     * [player]'s client leaves Paper as a person quits and stays away until [rejoin]; it is the latest
     * stimulus. It stays the attempt's player meanwhile.
     */
    suspend fun quit(player: GamePlayer) {
        if (player in away) {
            called()
            throw RequirementRefused("${player.name} already quit; rejoin it before it quits again")
        }
        val stayers = present - player
        // The client leaves even when no answer comes, so nothing may wait for it from here on.
        away += player
        step("quit ${player.name}") {
            unlessLost("the anchors of ${stayers.names}") { anchor(stayers) }
            unlessLost("Paper to see ${player.name} leave") { session.quit(player) }
        }
    }

    /** [player], away since its [quit], joins Paper again; it is the latest stimulus. */
    suspend fun rejoin(player: GamePlayer) {
        if (player !in away) {
            called()
            throw RequirementRefused("${player.name} is on Paper; only a player who quit can rejoin")
        }
        step("rejoin ${player.name}") {
            // Paper sends a player who left no marker, so the one rejoining counts what its client sends after its
            // last record before the rejoin; it sent none since Paper saw it leave.
            val stayers = unlessLost("the anchors of ${present.names}") { marked(present) }
            anchors = stayers + (player to (lastSent[player] ?: 0L))
            unlessLost("Paper to take ${player.name} back") { session.rejoin(player) }
        }
        away -= player
    }

    /** Reads the anchor of each of [players] before a stimulus, as the latest one; returns them. */
    private suspend fun anchor(players: List<GamePlayer>): Map<GamePlayer, Long> = marked(players).also { anchors = it }

    /**
     * The record covering a marker Paper sends each of [players] now, by its sequence number, without
     * moving the latest stimulus: a window that held reads it to judge its never checks up to it.
     */
    suspend fun covers(players: Collection<GamePlayer>): Map<GamePlayer, Long> =
        unlessLost("the markers covering ${players.names}") { marked(players) }

    private suspend fun marked(players: Collection<GamePlayer>): Map<GamePlayer, Long> =
        coroutineScope { players.map { async { it to session.anchor(it) } }.awaitAll().toMap() }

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

    /** The answer of [call], unless a client of the attempt is lost first: it answers nothing then. */
    private suspend fun <T> unlessLost(
        waitingFor: String,
        call: suspend () -> T,
    ): T =
        coroutineScope {
            val answer = async { call() }
            select {
                answer.onAwait { it }
                lost.onAwait { failure ->
                    answer.cancel()
                    thrown += failure
                    throw observed(failure)
                }
                onTimeout(answerLimit) {
                    answer.cancel()
                    throw StepUnanswered("${stepping ?: "a window"}: no answer within $answerLimit for $waitingFor; the game hangs")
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

/**
 * How long a step waits for one answer of the game: an anchor, a probe, an input, a quit or a rejoin. A player
 * joining Paper again takes the longest, some seconds; past this the game hangs.
 */
internal val ANSWER_LIMIT: Duration = 60.seconds

/** The names of [this] players, as a step names them. */
private val Collection<GamePlayer>.names: String get() = if (isEmpty()) "no player" else joinToString { it.name }
