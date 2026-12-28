package com.typewritermc.playtest

import com.typewritermc.playtest.wire.Wire
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import skirout.harness.v1.test_run.Conclusion
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.test_run.Step
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.ClientTask
import skirout.harness.v1.wire.Hello
import skirout.harness.v1.wire.InputStep
import skirout.harness.v1.wire.Lease
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.PlayerClaim
import skirout.harness.v1.wire.PlayerEvent
import skirout.harness.v1.wire.Probe
import skirout.harness.v1.wire.ProbeAction
import skirout.harness.v1.wire.Request
import skirout.harness.v1.wire.Result
import skirout.harness.v1.wire.Role
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import java.net.Socket
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicLong
import kotlin.concurrent.thread
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes

/** The game could not run a requirement; [message] says why and where the logs are. */
class GameUnavailable(
    message: String,
    cause: Throwable? = null,
) : IllegalStateException(message, cause)

/** The pool can never run this requirement, for example since it claims more players than the pool holds. */
class RequirementDeclined(
    message: String,
) : RequirementRefused(message)

/** A probe could not arrange what the requirement asked for; [message] says why. */
class ProbeFailed(
    message: String,
) : AssertionError(message)

/** Paper could not take back a player who quit and joined again; [message] says why. */
class RejoinFailed(
    message: String,
) : AssertionError(message)

/** The client could not perform an input as a person would; [message] says which step failed. */
class InputFailed(
    message: String,
) : AssertionError(message)

/**
 * One test JVM's connection to the game pool. Requirements submit through it, and it routes what the
 * pool sends back: leases to the waiting submission, probe replies to the waiting call, and each
 * leased player's perception stream to the attempt holding that player.
 */
internal class PoolSession private constructor(
    private val socket: Socket,
    private val settings: PlaytestSettings,
    private val leaseLimit: Duration,
) : AttemptPool {
    private val output = DataOutputStream(BufferedOutputStream(socket.getOutputStream()))
    private val submissions = AtomicLong()
    private val requests = AtomicLong()
    private val leases = ConcurrentHashMap<SubmissionId, Leasing>()
    private val replies = ConcurrentHashMap<Long, CompletableDeferred<Answer>>()
    private val attempts = ConcurrentHashMap<String, Attempt>()

    private val ended = CompletableDeferred<Unit>()

    @Volatile
    private var broken: GameUnavailable? = null

    // Set once an attempt could not remove its content: no later attempt is submitted, and none already submitted runs
    // a body once leased, as each would run on top of it. The attempts already running go on, so they end as usual.
    @Volatile
    private var leftLive: GameUnavailable? = null

    /**
     * A submission waiting for its lease. The reader thread starts its [Attempt] as the lease arrives,
     * so the records that follow the lease find it.
     */
    private class Leasing(
        val requirementCode: RequirementCode,
    ) {
        val attempt = CompletableDeferred<Attempt>()
    }

    fun send(message: Message) {
        broken?.let { throw it }
        synchronized(output) { Wire.write(output, message) }
    }

    /**
     * One attempt of a requirement to run, reported as case [testId] of [requirement]: [bodies] in order
     * on the [players] it claims, each with [content] written for those players around it.
     */
    class Planned(
        val testId: String,
        val requirement: String,
        val demonstrates: Demonstrates,
        val players: PlayerClaim,
        val bodies: List<suspend RequirementScope.() -> Unit>,
        val content: List<AttemptContent> = emptyList(),
    )

    /** The case [testId] made its last attempt: the pool notes in its entry what this session concluded of it. */
    fun concluded(
        testId: String,
        conclusion: Conclusion,
    ) = send(Message.createConcluded(testId = testId, conclusion = conclusion))

    /**
     * Runs one attempt of a requirement: waits for its lease and runs its bodies in order, then reports
     * the outcome. Before each body after the first, the pool releases and claims the same players
     * again, as the next attempt would get them: wiped and in a new region. Returns why it failed, or null.
     * Once an attempt of this session left content live, every later one fails with that: unsubmitted, or once leased
     * without running a body, so the pool frees its players.
     */
    suspend fun attempt(planned: Planned): Throwable? {
        leftLive?.let { return it }
        val submission = SubmissionId(submissions.incrementAndGet())
        val code = RequirementCode.of(planned.bodies.first())
        var attempt =
            try {
                lease(submission, code) {
                    send(
                        Message.createSubmit(
                            submission = submission.value,
                            testId = planned.testId,
                            requirement = planned.requirement,
                            players = planned.players,
                            demonstrates = planned.demonstrates,
                        ),
                    )
                }
            } catch (
                @Suppress("TooGenericExceptionCaught") unleased: Throwable,
            ) {
                return unleased
            }
        val started = System.nanoTime()
        var failure: Throwable? = null
        val steps = mutableListOf<Step>()
        for ((index, body) in planned.bodies.withIndex()) {
            if (index > 0) {
                attempt.players.forEach { attempts.remove(it.name) }
                attempt = lease(submission, code) { send(Message.createReclaim(submission = submission.value)) }
            }
            // Content another attempt left live while this one waited for its lease: its body would run on top of it.
            leftLive?.let {
                failure = it
                break
            }
            failure = runBody(attempt, planned.content, body)
            steps += attempt.steps
            attempt.leftLive?.let { left -> failure = leftLive(left, failure) }
            if (failure != null) break
        }
        attempt.players.forEach { attempts.remove(it.name) }
        report(submission, attempt, (System.nanoTime() - started) / 1_000_000, failure, steps)
        return failure
    }

    /** Tells the pool how [submission] ended: after [durationMillis], with [failure] or none, and its [steps]. */
    private fun report(
        submission: SubmissionId,
        attempt: Attempt,
        durationMillis: Long,
        failure: Throwable?,
        steps: List<Step>,
    ) = send(
        Message.ResultWrapper(
            Result(
                submission = submission.value,
                durationMillis = durationMillis,
                failure = failure?.described,
                firstBroken = failure?.let { attempt.requirementLine(it.stackTrace) ?: (it as? WindowMissed)?.at },
                steps = steps,
            ),
        ),
    )

    /**
     * Runs [body] on [attempt] with [content] written around it; returns why it failed: by a lost client
     * the body never met first, else by the body's own failure, or null.
     */
    private suspend fun runBody(
        attempt: Attempt,
        content: List<AttemptContent>,
        body: suspend RequirementScope.() -> Unit,
    ): Throwable? {
        val failure = attempt.outcome(content, body)
        val untaken = attempt.untakenFailures().firstOrNull() ?: return failure?.let(attempt::located)
        failure?.let(untaken::addSuppressed)
        return attempt.located(untaken)
    }

    /**
     * Content [left] is still live: the attempt that wrote it, which ended with [failure], fails with what this returns
     * instead, and so does every attempt the session would submit after it, without the pool hearing of them.
     */
    private fun leftLive(
        left: ContentLeftLive,
        failure: Throwable?,
    ): GameUnavailable =
        GameUnavailable("${left.message}; no later attempt of this session runs, as each would run on top of it", left).also {
            if (failure != null && failure !== left) it.addSuppressed(failure)
            leftLive = leftLive ?: it
        }

    /** Waits for the lease of [submission] that [ask] asks the pool for. */
    private suspend fun lease(
        submission: SubmissionId,
        code: RequirementCode,
        ask: () -> Unit,
    ): Attempt {
        val leasing = Leasing(code)
        leases[submission] = leasing
        broken?.let { leasing.attempt.completeExceptionally(it) }
        return try {
            ask()
            withTimeoutOrNull(leaseLimit) { leasing.attempt.await() }
                ?: GameUnavailable(
                    "submission ${submission.value} got no lease of its players within $leaseLimit: the game pool hangs; see ${settings.poolLog}",
                ).let { hung ->
                    fail(hung)
                    throw hung
                }
        } finally {
            leases.remove(submission)
        }
    }

    /** [player]'s client leaves Paper as a person quits; returns once Paper saw the player leave. */
    override suspend fun quit(player: GamePlayer) {
        answer<Answer>(requests.incrementAndGet()) { request -> Message.createQuit(request = request, player = player.uuid.toString()) }
    }

    /** [player]'s client joins Paper again; returns once it is in the world and Paper sent it all it holds for it. */
    override suspend fun rejoin(player: GamePlayer) {
        val rejoined =
            answer<Answer.RejoinedWrapper>(requests.incrementAndGet()) { request ->
                Message.createRejoin(request = request, player = player.uuid.toString())
            }.value
        rejoined.failure?.let { throw RejoinFailed(it) }
    }

    /** Paper runs [action] for [players]; returns once Paper sent their clients all it caused. */
    override suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    ) {
        val probe = Probe(players = players.map { it.uuid.toString() }, action = action)
        val done = request<Answer.ProbeDoneWrapper>(Ask.ProbeWrapper(probe)).value
        done.failure?.let { throw ProbeFailed(it) }
    }

    /** The sequence number of the record [player]'s client sent covering the marker Paper sent it now. */
    override suspend fun anchor(player: GamePlayer): Long =
        request<Answer.AnchoredWrapper>(Ask.createAnchor(player = player.uuid.toString())).value.sequence

    /** [player]'s client runs [steps]; returns the sequence number of the last record it sent before the first one ran. */
    override suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
    ): Long {
        val done = request<Answer.InputDoneWrapper>(player, ClientTask.createInput(steps = steps)).value
        done.failure?.let { throw InputFailed(it) }
        return done.sequence
    }

    /** Ends the session: once every session of the run ended, the pool marks the run file ended. */
    suspend fun end() {
        send(Message.END)
        ended.await()
        socket.close()
    }

    /** Asks [player]'s client to run [task] under a fresh request id and returns its answer. */
    private suspend inline fun <reified T : Answer> request(
        player: GamePlayer,
        task: ClientTask,
    ): T = request(Ask.createClient(player = player.uuid.toString(), task = task))

    /** Asks the game [ask] under a fresh request id and returns its answer. */
    private suspend inline fun <reified T : Answer> request(ask: Ask): T =
        answer(requests.incrementAndGet()) { request -> Message.RequestWrapper(Request(id = request, ask = ask)) }

    /** Sends the message [message] builds from [request] and returns the answer to it, which must be a [T]. */
    private suspend inline fun <reified T : Answer> answer(
        request: Long,
        crossinline message: (Long) -> Message,
    ): T =
        when (val answer = waitFor(replies, request) { send(message(request)) }) {
            is T -> answer
            else -> throw GameUnavailable("the game answered request $request with ${answer.kind}, which does not answer it")
        }

    private suspend fun <K : Any, T> waitFor(
        pending: ConcurrentHashMap<K, CompletableDeferred<T>>,
        key: K,
        ask: () -> Unit,
    ): T {
        val reply = CompletableDeferred<T>()
        pending[key] = reply
        broken?.let { reply.completeExceptionally(it) }
        ask()
        return try {
            reply.await()
        } finally {
            pending.remove(key)
        }
    }

    private fun read() {
        val input = DataInputStream(BufferedInputStream(socket.getInputStream()))
        try {
            while (true) dispatch(Wire.read(input))
        } catch (closed: IOException) {
            if (!ended.isCompleted) {
                fail(
                    GameUnavailable("the game pool broke the connection before the run ended; see ${settings.poolLog}", closed),
                )
            }
        }
    }

    private fun dispatch(message: Message) {
        when (message) {
            is Message.LeaseWrapper -> {
                val lease = message.value
                leases[SubmissionId(lease.submission)]?.let { leasing -> leasing.attempt.complete(start(lease, leasing)) }
            }

            is Message.DeclinedWrapper -> {
                val declined = message.value
                leases[SubmissionId(declined.submission)]?.attempt?.completeExceptionally(RequirementDeclined(declined.reason))
            }

            is Message.ReplyWrapper -> {
                val reply = message.value
                replies[reply.request]?.complete(reply.answer)
            }

            is Message.PlayerEventWrapper -> {
                deliver(message.value)
            }

            is Message.RefusedWrapper -> {
                fail(GameUnavailable(message.value.reason))
            }

            Message.ENDED -> {
                ended.complete(Unit)
            }

            else -> {
                fail(GameUnavailable("the game pool sent ${message.kind}, which a session never receives"))
            }
        }
    }

    /** Hands [event] to the attempt that holds its player; nobody holds a released player. */
    private fun deliver(event: PlayerEvent) {
        val attempt = attempts[event.player] ?: return
        val player = attempt.player(event.player)
        val happened = event.happened
        attempt.deliver(
            when (happened) {
                is PlayerEvent.Happened.PerceivedWrapper -> {
                    Attempt.Event.Perceived(player, happened.value)
                }

                is PlayerEvent.Happened.ClientLostWrapper -> {
                    Attempt.Event.Failed(player, ClientLost(player.name, happened.value))
                }

                else -> {
                    return fail(GameUnavailable("the game pool sent ${happened.kind} for ${event.player}, which this build does not know"))
                }
            },
        )
    }

    private fun fail(cause: GameUnavailable) {
        broken = cause
        leases.values.forEach { it.attempt.completeExceptionally(cause) }
        replies.values.forEach { it.completeExceptionally(cause) }
        attempts.values.forEach { it.fail(cause) }
        ended.completeExceptionally(cause)
    }

    private fun start(
        lease: Lease,
        leasing: Leasing,
    ): Attempt {
        val attempt =
            Attempt(
                this,
                AttemptLease(
                    SubmissionId(lease.submission),
                    lease.players.map { GamePlayer(it.name, UUID.fromString(it.uuid)) },
                    lease.region,
                ),
                leasing.requirementCode,
            )
        attempt.players.forEach { attempts[it.name] = attempt }
        return attempt
    }

    private fun Attempt.player(name: String): GamePlayer = players.first { it.name == name }

    companion object {
        /** Connects to the game pool of this run, which the build started. */
        fun open(
            settings: PlaytestSettings = PlaytestSettings.fromSystemProperties(),
            leaseLimit: Duration = LEASE_LIMIT,
        ): PoolSession {
            val socket = connectToPool(settings)
            val session = PoolSession(socket, settings, leaseLimit)
            session.send(Message.HelloWrapper(Hello(role = Role.SESSION, name = "pid ${ProcessHandle.current().pid()}")))
            session.send(Message.createJoin(run = settings.run))
            thread(name = "playtest-session", isDaemon = true) { session.read() }
            return session
        }
    }
}

/**
 * How long an attempt waits for the pool to lease it its players. The pool runs one attempt at a time and each step of
 * one is bounded, so the attempts queued before it and the game's boot end within it; past it the pool hangs. The whole
 * suite waits in this queue, about 10 minutes of it on a slow CI runner. When the suite outgrows this limit, make the
 * suite faster instead of raising it.
 */
internal val LEASE_LIMIT: Duration = 15.minutes
