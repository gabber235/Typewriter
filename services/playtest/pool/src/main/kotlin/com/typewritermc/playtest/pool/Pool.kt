package com.typewritermc.playtest.pool

import com.typewritermc.playtest.launch.PoolFile
import com.typewritermc.playtest.pool.PaperRules.Do
import com.typewritermc.playtest.wire.Wire
import com.typewritermc.playtest.wire.paceMillis
import skirout.harness.v1.test_run.LossCause
import skirout.harness.v1.test_run.PartKind
import skirout.harness.v1.test_run.Step
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.ClientLoss
import skirout.harness.v1.wire.Lease
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.PaperAsk
import skirout.harness.v1.wire.Player
import skirout.harness.v1.wire.PlayerEvent
import skirout.harness.v1.wire.Region
import skirout.harness.v1.wire.Reply
import skirout.harness.v1.wire.Request
import skirout.harness.v1.wire.Result
import skirout.harness.v1.wire.Role
import skirout.harness.v1.wire.Submit
import java.io.BufferedInputStream
import java.io.DataInputStream
import java.io.IOException
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketException
import java.nio.channels.FileChannel
import java.nio.file.Files
import java.nio.file.StandardOpenOption
import java.util.UUID
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import kotlin.system.exitProcess

/**
 * Starts the pool for the pool folder. The build's game run starts it once and ends its run by closing
 * its standard input, which also ends when the build dies. The lock file makes it the only pool there;
 * another pool holds it only while another build runs in the same folder, so this one exits at once.
 * Test JVMs find the pool by the pool file it writes once it listens and removes as it exits.
 */
fun main() {
    val settings = PoolSettings.fromSystemProperties()
    Files.createDirectories(settings.poolDir)
    val lockFile = FileChannel.open(settings.poolDir.resolve("pool.lock"), StandardOpenOption.CREATE, StandardOpenOption.WRITE)
    val lock = lockFile.tryLock() ?: exitProcess(0)
    Files.createDirectories(settings.run.logs)
    val poolFile = settings.poolDir.resolve(PoolFile.NAME)
    ServerSocket(0, BACKLOG, InetAddress.getLoopbackAddress()).use { server ->
        // The build appends the pool's output to its log, which the pool that holds the lock empties, so
        // the log holds this run alone.
        FileChannel.open(settings.poolLog, StandardOpenOption.CREATE, StandardOpenOption.WRITE).use { it.truncate(0) }
        val pool = Pool(settings, server)
        onEndOf(System.`in`) { pool.stop() }
        PoolFile.of(server.localPort, settings.run.id).write(poolFile)
        try {
            pool.run()
        } finally {
            Files.deleteIfExists(poolFile)
            lock.release()
        }
    }
    exitProcess(0)
}

private const val BACKLOG = 16

/**
 * The pool's single loop: every connection and process reports into one queue, and only this loop
 * touches the pool's state. It boots the game, hands each submitted attempt the players it claims once
 * they are free, wiped and in a region of its own, routes each attempt's messages, and stops once the
 * build ends its run. A lease that runs
 * out before its session sends the result ends the attempt, so a stuck session cannot keep players.
 */
internal class Pool(
    private val settings: PoolSettings,
    private val server: ServerSocket,
) {
    private sealed interface Event {
        data class Joined(
            val peer: Peer,
        ) : Event

        data class Received(
            val peer: Peer,
            val message: Message,
        ) : Event

        data class Left(
            val peer: Peer,
        ) : Event

        data class Exited(
            val part: Part,
        ) : Event

        /** The build ended the run. */
        data object Stop : Event

        /** Paper's boot may have outlived its limit. */
        data object BootTimedOut : Event
    }

    /** One warm client and its player. A lost client's player waits for a new client of the same name. */
    private class Client(
        val player: Player,
    ) {
        var part: Part? = null
        var peer: Peer? = null
        var lost = false

        /** Where its player stands while its attempt sent it away from Paper, or null while it plays as usual. */
        var away: Away? = null
    }

    /**
     * One attempt from its claim to its result. Paper claims its players first, then each client resets,
     * then the session gets the lease and the records the clients sent since their reset. Attempts run
     * side by side, its [group], get their leases at the same moment, once every one of them reset.
     */
    private class Attempt(
        val id: AttemptId,
        val submission: Submission,
        val players: List<Player>,
        val region: Region,
    ) {
        val session: Peer get() = submission.session
        val submit: Submit get() = submission.submit

        val reset = mutableSetOf<String>()

        // The latest record each player perceived, as its player event.
        val fresh = mutableMapOf<String, Message>()
        var started = false
        var group: List<Attempt> = listOf(this)

        /** When its lease runs out, in wall clock milliseconds, once it holds one. */
        var deadline: Long? = null

        /** Whether it holds the player named [name]. */
        fun holds(name: String) = players.any { it.name == name }
    }

    /**
     * One attempt a session submitted, from its submit until it finishes, across every body it runs:
     * waiting for its players, running an [Attempt] on them, or parked with them until nothing holds
     * them out. It keeps the pool's steps for its run file. It ends one way: [finish].
     */
    private inner class Submission(
        val session: Peer,
        val submit: Submit,
        state: State,
    ) {
        val id = SubmissionId(submit.submission)
        val key: Pair<Peer, SubmissionId> get() = session to id
        val timing = Timing(System.currentTimeMillis())

        var state: State = state
            private set

        /** The players it waits for in line. */
        val claim: Claim get() = Claim(submit.submission, submit.players, submit.kind.paceMillis)

        val running: Attempt? get() = (state as? State.Running)?.attempt

        /** It runs [attempt] from now on. */
        fun run(attempt: Attempt) {
            state = State.Running(attempt)
        }

        /**
         * Its running attempt ends for [why] and it goes on with the same players: it waits with them until
         * nothing holds them out, then claims them again for its next body.
         */
        fun park(why: String) {
            val attempt = running ?: return
            end(attempt, why)
            timing.since = System.currentTimeMillis()
            state = State.Parked(attempt.players)
        }

        /**
         * Its running attempt, not leased yet, ends for [why]: its players serve the next claims, and it
         * goes back in line on its own.
         */
        fun requeue(why: String) {
            val attempt = running ?: return
            end(attempt, why)
            claims.release(attempt.players)
            claims.submit(session, claim)
            state = State.Queued(++nextTogether)
            timing.since = System.currentTimeMillis()
        }

        /**
         * It ended with [result], for [why]: the one way a submission ends. The run records it with the
         * pool's steps, and the players it holds serve the next claims.
         */
        fun finish(
            result: Result,
            why: String,
        ) {
            runs.record(submit, result, timing.steps)
            forget(why)
        }

        /** It is gone for [why], as when it finished or its session left: the players it holds serve the next claims. */
        fun forget(why: String) {
            submissions.remove(key)
            when (val state = state) {
                is State.Running -> {
                    release(state.attempt, why)
                }

                is State.Parked -> {
                    claims.release(state.players)
                }

                is State.Queued -> {}
            }
        }
    }

    /** Where a [Submission] is: waiting for its players, running an attempt on them, or parked with them between bodies. */
    private sealed interface State {
        /** Waiting for its players, with the submissions submitted [together] with it. */
        data class Queued(
            val together: Long,
        ) : State

        data class Running(
            val attempt: Attempt,
        ) : State

        /** Between bodies, holding [players] until nothing holds them out. */
        data class Parked(
            val players: List<Player>,
        ) : State
    }

    /** Work that hung on a player and still runs, keeping the player out of every claim, and the case whose attempt it hung in. */
    private class HungWork(
        val testId: String,
    ) {
        val works = mutableListOf<String>()
    }

    /**
     * The pool's part of one submission's attempt, for the steps of its run file: since when it waited
     * for what comes next (its players, then their wipe), and the steps it took so far.
     */
    private class Timing(
        var since: Long,
    ) {
        val steps = mutableListOf<Step>()

        /** One step ended now: it began at [since], and the next one begins now. */
        fun took(says: String) {
            val now = System.currentTimeMillis()
            steps += Step(atMillis = since, actor = null, says = says, durationMillis = now - since)
            since = now
        }
    }

    private val events = LinkedBlockingQueue<Event>()
    private val clients =
        (1..settings.clients).map {
            Client(Player(name = "gv-$it", uuid = UUID.nameUUIDFromBytes("OfflinePlayer:gv-$it".toByteArray()).toString()))
        }
    private val claims = Claims<Peer, Player>(clients.map { it.player })

    /** Sessions the pool refused as they joined: what they still send is dropped until they leave. */
    private val refused = mutableSetOf<Peer>()

    /** The sessions connected now; the run ends complete only once every one of them left. */
    private val sessions = mutableSetOf<Peer>()

    /** Whether the build ended the run. */
    private var stopped = false

    // Every submission that has not finished, in the order its session submitted it.
    private val submissions = linkedMapOf<Pair<Peer, SubmissionId>, Submission>()
    private val hung = mutableMapOf<String, HungWork>()

    // The run's file is written as the pool takes up the run, naming the players hung work keeps out.
    private val runs = RunRecords(settings.run.id, settings.run.file, settings.run.logs, settings.run.policy, stillOut = { stillOut() })

    // The attempts that run now, by id, in the order they started.
    private val attempts = linkedMapOf<Long, Attempt>()
    private val requests = Routes<Peer, Long>()
    private val barriers = Routes<Peer, Int>()
    private lateinit var game: Game
    private lateinit var shared: Server
    private var failure: String? = null

    private var nextAttempt = 0L
    private var nextTogether = 0L

    // Every client was ready once: the game booted, and from then on the pool lends players.
    private var booted = false

    /**
     * The game could not start for [cause]: the run file says so, and the pool exits with the cause in its
     * log, so the build's test JVMs find no pool of their run and point at that log. Returns [cause] to rethrow.
     */
    private fun couldNotStart(cause: Exception): Exception {
        couldNotRun("the game could not start: $cause; see ${settings.poolLog}")
        return cause
    }

    fun run() {
        thread(name = "playtest-pool-accept", isDaemon = true) { accept() }
        val startedAt = System.nanoTime()
        game =
            try {
                Game.start(settings, server.localPort, clients.map { it.player.name })
            } catch (cannot: IOException) {
                throw couldNotStart(cannot)
            } catch (cannot: IllegalStateException) {
                throw couldNotStart(cannot)
            }
        runs.started("pool", PartKind.POOL, settings.poolLog)
        shared = Server(game.paper, SharedPaper(game.paper.name, clients.map { it.player.name }.toSet()))
        shared.part = game.paperPart
        shared.bootedAt = startedAt
        game.parts.forEach { part ->
            watch(part)
            clients.firstOrNull { it.player.name == part.player }?.part = part
        }
        bootLimit()
        try {
            while (!stopped) {
                next()?.let(::handle)
                val now = System.currentTimeMillis()
                attempts.values.filter { attempt -> attempt.deadline?.let { it <= now } == true }.forEach(::expire)
            }
            // The build's tests all ended, unless the build died: a session still connected leaves the run cut short.
            if (sessions.isEmpty()) runs.finished()
            server.close()
        } finally {
            game.stop()
        }
    }

    /** The build ends the run: the pool stops once the events before this one are handled. */
    fun stop() = events.put(Event.Stop)

    /** The next event, or null once a lease may have run out first. */
    private fun next(): Event? {
        val leaseEnds = attempts.values.mapNotNull { it.deadline }.minOrNull() ?: return events.take()
        return events.poll(maxOf(0, leaseEnds - System.currentTimeMillis()), TimeUnit.MILLISECONDS)
    }

    private fun handle(event: Event) {
        when (event) {
            is Event.Joined -> {
                joined(event.peer)
            }

            is Event.Received -> {
                received(event.peer, event.message)
            }

            is Event.Left -> {
                left(event.peer)
            }

            is Event.Exited -> {
                exited(event.part)
            }

            Event.BootTimedOut -> {
                act(shared.rules.bootTimedOut())
            }

            Event.Stop -> {
                stopped = true
            }
        }
    }

    private fun joined(peer: Peer) {
        when (peer.role) {
            Role.SESSION -> {
                sessions += peer
                failure?.let { peer.send(Message.createRefused(reason = it)) }
            }

            Role.PAPER -> {
                if (peer.hello.name != shared.name) return peer.close()
                shared.peer = peer
                PoolLog.line("${shared.name} connected after ${seconds(shared.bootedAt)}")
                act(shared.rules.connected())
            }

            Role.CLIENT -> {
                val client = clients.firstOrNull { it.player.name == peer.hello.name } ?: return peer.close()
                client.peer = peer
                connect(client)
            }

            // serve takes no hello of a role this build does not know.
            else -> {}
        }
    }

    /** Sends [client] to Paper once both are connected to the pool. */
    private fun connect(client: Client) {
        if (shared.peer == null) return
        client.peer?.send(Message.createConnect(host = "127.0.0.1", port = shared.port))
    }

    private fun received(
        peer: Peer,
        message: Message,
    ) {
        when (peer.role) {
            // What a refused session still sends is dropped until it leaves.
            Role.SESSION -> {
                if (peer !in refused) fromSession(peer, message)
            }

            Role.PAPER -> {
                if (peer == shared.peer) fromPaper(message)
            }

            Role.CLIENT -> {
                clients.firstOrNull { it.peer == peer }?.let { fromClient(it, message) }
            }

            // serve takes no hello of a role this build does not know.
            else -> {}
        }
    }

    private fun fromSession(
        session: Peer,
        message: Message,
    ) {
        (ofSession[message.kind] ?: ::toGame)(session, message)
    }

    /** What the pool does with each kind of message a session sends; every other kind is for the game ([toGame]). */
    private val ofSession: Map<Message.Kind, (Peer, Message) -> Unit> =
        mapOf(
            Message.Kind.JOIN_WRAPPER to handler<Message.JoinWrapper> { session, it -> join(session, it.value) },
            Message.Kind.QUEUE_WRAPPER to handler<Message.QueueWrapper> { session, it -> queue(session, it.value.together) },
            Message.Kind.END_CONST to { session, _ -> session.send(Message.ENDED) },
            Message.Kind.RECLAIM_WRAPPER to handler<Message.ReclaimWrapper> { session, it -> reclaim(session, it.value) },
            Message.Kind.SETTLE_WRAPPER to handler<Message.SettleWrapper> { session, it -> settle(session, it.value.id) },
            Message.Kind.QUIT_WRAPPER to handler<Message.QuitWrapper> { session, it -> quit(session, it.value) },
            Message.Kind.REJOIN_WRAPPER to handler<Message.RejoinWrapper> { session, it -> rejoin(session, it.value) },
            Message.Kind.RESULT_WRAPPER to handler<Message.ResultWrapper> { session, it -> result(session, it.value) },
            Message.Kind.CONCLUDED_WRAPPER to
                handler<Message.ConcludedWrapper> {
                    _,
                    it,
                    ->
                    it.value.let { c -> runs.concluded(c.testId, c.touched, c.pacing, c.conclusion) }
                },
        )

    /** [session]'s attempt for submission [id] ended its body; it is settled once its players' work is quiet. */
    private fun settle(
        session: Peer,
        id: Long,
    ) {
        // An attempt whose lease ran out runs no work that could still reach a later attempt.
        val attempt = attemptOf(session, id) ?: return session.send(Message.createSettled(id = id))
        shared.peer?.send(Message.createSettle(id = attempt.id.value)) ?: session.send(Message.createSettled(id = id))
    }

    /**
     * [session] joins the pool's run. A session of another run is refused: its test JVM found this pool
     * through the pool file of its own run, so it reaches this pool only when its own pool exited between
     * that read and its connection and this pool took up the port.
     */
    private fun join(
        session: Peer,
        join: Message.Join,
    ) {
        if (join.run == settings.run.id) return
        refused += session
        session.sendLast(Message.createRefused(reason = "this pool serves the run ${settings.run.id}, not the run ${join.run}"))
    }

    /** [session]'s attempt ended with [result]: the run records it and its players serve the next claims. */
    private fun result(
        session: Peer,
        result: Result,
    ) {
        val attempt = attemptOf(session, result.submission) ?: return
        attempt.submission.finish(result, "its session sent its result")
    }

    /** Queues the claim of the attempts in [together], side by side, or declines each at once when the pool could never serve them. */
    private fun queue(
        session: Peer,
        together: List<Submit>,
    ) {
        val key = ++nextTogether
        val queued = together.map { Submission(session, it, State.Queued(key)) }
        try {
            claims.submit(session, *queued.map { it.claim }.toTypedArray())
        } catch (unservable: IllegalArgumentException) {
            for (submission in queued) {
                val submit = submission.submit
                val reason = "${submit.requirement} cannot run here: ${unservable.message}"
                session.send(Message.createDeclined(submission = submit.submission, reason = reason))
                submission.finish(failed(submit, 0, reason), "the pool can never serve it")
            }
            return
        }
        queued.forEach { submissions[it.key] = it }
        lend()
    }

    /**
     * What a session sends the game for its attempts' players: probes, queries and steps for Paper;
     * inputs and captures for their clients. A message naming a player no attempt of the session holds reaches neither.
     */
    private fun toGame(
        session: Peer,
        message: Message,
    ) {
        val named = playersNamedBy(message)
        if (named == null) return PoolLog.line("$session sent ${message.kind}, which a session never sends")
        if (named.isEmpty() || !named.all { holds(session, it) }) return
        val paper = shared.peer
        when (message) {
            is Message.RequestWrapper -> {
                val request = message.value
                val ask = request.ask
                if (ask is Ask.ClientWrapper) route(clientOf(ask.value.player)?.peer, session, request) else route(paper, session, request)
            }

            is Message.StepUntilWrapper -> {
                val step = message.value
                paper?.send(step.copy(barrier = barriers.route(session, step.barrier).toInt()).let(Message::StepUntilWrapper))
            }

            is Message.StopSteppingWrapper -> {
                paper?.send(message)
            }

            // playersNamedBy turned every other message away above.
            else -> {}
        }
    }

    /** Sends [peer] the session's [request] under a pool wide request id, remembering which session asked under which id. */
    private fun route(
        peer: Peer?,
        session: Peer,
        request: Request,
    ) {
        peer?.send(Message.RequestWrapper(request.copy(id = requests.route(session, request.id))))
    }

    /** The players a message for the game acts on, or null for a message a session never sends. */
    private fun playersNamedBy(message: Message): List<String>? =
        when (message) {
            is Message.RequestWrapper -> playersAskedOf(message.value.ask)
            is Message.StepUntilWrapper -> listOf(message.value.player)
            is Message.StopSteppingWrapper -> listOf(message.value.player)
            else -> null
        }

    /** The players [ask] acts on, or null for an ask this build does not know. */
    private fun playersAskedOf(ask: Ask): List<String>? =
        when (ask) {
            is Ask.ClientWrapper -> {
                listOf(ask.value.player)
            }

            is Ask.PaperWrapper -> {
                when (val paper = ask.value) {
                    is PaperAsk.ProbeWrapper -> paper.value.players
                    is PaperAsk.QueryWrapper -> listOf(paper.value.player)
                    is PaperAsk.ExpectWrapper -> paper.value.players
                    else -> null
                }
            }

            else -> {
                null
            }
        }

    private fun holds(
        session: Peer,
        player: String,
    ) = attemptHeldBy(session, player) != null

    /** The leased attempt [session] runs on [player], if it holds that player. */
    private fun attemptHeldBy(
        session: Peer,
        player: String,
    ): Attempt? =
        attempts.values.firstOrNull { attempt ->
            attempt.session == session && attempt.started && attempt.players.any { it.uuid == player }
        }

    /**
     * [session]'s attempt sends its player away as a person quits: the client leaves Paper and joins
     * none, and the player stays on the lease. Paper seeing it leave answers the quit.
     */
    private fun quit(
        session: Peer,
        quit: Message.Quit,
    ) {
        if (attemptHeldBy(session, quit.player) ==
            null
        ) {
            return PoolLog.line("$session asked ${quit.player} to quit, which none of its attempts holds")
        }
        val client =
            clientOf(quit.player)?.takeIf { it.away == null && !it.lost }
                ?: return PoolLog.line("$session asked ${quit.player} to quit, whose client is away or lost")
        client.away = Away.Leaving(quit.request)
        client.peer?.send(Message.LEAVE)
    }

    /** [session]'s attempt asks its player, away since its quit, back: the client joins Paper again. */
    private fun rejoin(
        session: Peer,
        rejoin: Message.Rejoin,
    ) {
        attemptHeldBy(session, rejoin.player)
            ?: return PoolLog.line("$session asked ${rejoin.player} to rejoin, which none of its attempts holds")
        val client =
            clientOf(rejoin.player)?.takeIf { it.away == Away.Gone && !it.lost }
                ?: return PoolLog.line("$session asked ${rejoin.player} to rejoin, which is not away")
        client.away = Away.Joining(rejoin.request)
        arrive(client)
    }

    /**
     * Paper saw [left]'s player leave. A player its attempt sent away left on purpose: the quit is
     * answered, or, once its attempt ended, it comes back; any other leave loses its client ([Away.left]).
     */
    private fun playerLeft(left: Message.PlayerLeft) {
        val client = clientNamed(left.player)
        val cause = "its player left Paper (${left.reason.lowercase()})"
        val loss = LossCause.LeftPaperWrapper(left.reason.lowercase())
        val away = client?.away ?: return clientLost(left.player, cause, loss)
        when (val meaning = away.left()) {
            is Away.Left.QuitDone -> {
                client.away = Away.Gone
                attemptHolding(left.player)?.session?.send(
                    Message.createReply(request = meaning.request, answer = Answer.createQuitDone(tick = left.tick)),
                )
            }

            Away.Left.ComeBack -> {
                comeBack(client)
            }

            Away.Left.Lost -> {
                clientLost(left.player, cause, loss)
            }
        }
    }

    /** [client], away since its attempt ended, joins Paper again; its player serves claims once it steps there. */
    private fun comeBack(client: Client) {
        client.away = null
        arrive(client)
    }

    /**
     * [attempt] ends with players it sent away: each sits out of every claim until its client steps with
     * Paper again. One that left comes back now, one still leaving once Paper saw it leave, and one
     * joining Paper again goes on.
     */
    private fun bringBack(attempt: Attempt) {
        for (player in attempt.players) {
            val client = clientOf(player.uuid) ?: continue
            val away = client.away ?: continue
            claims.holdOut(client.player, Out.AWAY)
            when (away) {
                is Away.Leaving -> client.away = Away.Leaving(request = null)
                Away.Gone -> comeBack(client)
                is Away.Joining -> client.away = null
            }
        }
    }

    /** What Paper says about its attempts and itself; the rest is about its players. */
    private fun fromPaper(message: Message) {
        when (message) {
            is Message.ReplyWrapper -> {
                answer(message.value)
            }

            is Message.ClaimedWrapper -> {
                attempts[message.value.attempt]?.let { claimed(it, message.value.failure) }
            }

            is Message.ResumedWrapper -> {
                resumed(message.value)
            }

            is Message.SettledWrapper -> {
                attempts[message.value.id]?.let(::settled)
            }

            is Message.PaperReadyWrapper -> {
                paperReady(message.value.failure)
            }

            else -> {
                aboutPlayers(message)
            }
        }
    }

    /** What Paper says about its players: their work, their leaving and their clients. */
    private fun aboutPlayers(message: Message) {
        when (message) {
            is Message.PlayerEventWrapper -> {
                fromPaper(message.value)
            }

            is Message.HungEndedWrapper -> {
                hungEnded(message.value)
            }

            is Message.PlayerLeftWrapper -> {
                playerLeft(message.value)
            }

            is Message.ClientStalledWrapper -> {
                clientLost(
                    message.value.player,
                    "it acked no tick for 5 s after tick ${message.value.lastAcked}",
                    LossCause.STALLED,
                )
            }

            else -> {
                PoolLog.line("${shared.name} sent ${message.kind}, which Paper never sends")
            }
        }
    }

    private fun fromPaper(event: PlayerEvent) {
        when (event.happened) {
            is PlayerEvent.Happened.WorkHungWrapper -> workHung(event)
            is PlayerEvent.Happened.WorkFailedWrapper -> attemptHolding(event.player)?.session?.send(Message.PlayerEventWrapper(event))
            else -> PoolLog.line("${shared.name} sent ${event.happened.kind}, which Paper never sends")
        }
    }

    /** Paper's work for [attempt]'s players is quiet: its session hears the attempt settled. */
    private fun settled(attempt: Attempt) {
        attempt.session.send(Message.createSettled(id = attempt.submit.submission))
    }

    /** Paper took back a player that rejoined its attempt, or could not. */
    private fun resumed(message: Message.Resumed) {
        val attempt = attempts[message.attempt] ?: return
        val client = attempt.players.mapNotNull { clientOf(it.uuid) }.firstOrNull { it.away is Away.Joining } ?: return
        val joining = client.away as Away.Joining
        client.away = null
        val failure = message.failure?.let { "${shared.name} could not take it back: $it" }
        val answer = Answer.createRejoined(tick = message.tick, failure = failure)
        attempt.session.send(Message.createReply(request = joining.request, answer = answer))
    }

    /** Paper or a client answered a request with [reply]: the session that sent it gets it under its own request id. */
    private fun answer(reply: Reply) {
        requests.answer(reply.request)?.let { it.session.send(Message.ReplyWrapper(reply.copy(request = it.id))) }
    }

    private fun fromClient(
        client: Client,
        message: Message,
    ) {
        val name = client.player.name
        when (message) {
            Message.JOINED -> {
                joined(client)
            }

            Message.READY -> {
                ready(client)
            }

            Message.RESET_DONE -> {
                attemptHolding(name)?.let { reset(it, name) }
            }

            is Message.PlayerEventWrapper -> {
                fromClient(client, message)
            }

            is Message.ReplyWrapper -> {
                answer(message.value)
            }

            is Message.DisconnectedWrapper -> {
                disconnected(client, message.value)
            }

            else -> {
                PoolLog.line("$name sent ${message.kind}, which a client never sends")
            }
        }
    }

    private fun fromClient(
        client: Client,
        message: Message.PlayerEventWrapper,
    ) {
        val name = client.player.name
        when (val happened = message.value.happened) {
            is PlayerEvent.Happened.PerceivedWrapper -> attemptHolding(name)?.let { perceived(it, name, message) }
            is PlayerEvent.Happened.BarrierSeenWrapper -> barrierSeen(message.value.player, happened.value.barrier)
            else -> PoolLog.line("$name sent ${happened.kind}, which a client never sends")
        }
    }

    /** [client] is in Paper's world. */
    private fun joined(client: Client) {
        act(shared.rules.joined(client.player.name))
    }

    /** [client] lost Paper without being told to leave. */
    private fun disconnected(
        client: Client,
        message: Message.Disconnected,
    ) {
        PoolLog.line("The client of ${client.player.name} dropped off ${shared.name}: ${message.reason}")
        act(shared.rules.dropped(client.player.name, message.reason))
    }

    /** A record, the player event [message], reaches the attempt's session once it holds the lease; until then only each player's latest waits. */
    private fun perceived(
        attempt: Attempt,
        player: String,
        message: Message,
    ) {
        if (attempt.started) attempt.session.send(message) else attempt.fresh[player] = message
    }

    /** Paper claimed the attempt's players: each client resets, then the session gets the lease. */
    private fun claimed(
        attempt: Attempt,
        failure: String?,
    ) {
        val names = attempt.players.joinToString { it.name }
        if (failure != null) {
            val cause = "${shared.name} could not claim $names: $failure"
            return act(shared.rules.failed(cause))
        }
        attempt.players.forEach { clientOf(it.uuid)?.peer?.send(Message.RESET) }
    }

    /** One client of [attempt] reset. */
    private fun reset(
        attempt: Attempt,
        player: String,
    ) {
        attempt.reset += player
        lease(attempt.group)
    }

    /** Once every client of every attempt in [group] reset, each session gets its lease and each client's fresh record. */
    private fun lease(group: List<Attempt>) {
        if (group.any { it.started || it.reset.size < it.players.size }) return
        for (attempt in group) {
            attempt.started = true
            attempt.deadline = System.currentTimeMillis() + TimeUnit.SECONDS.toMillis(LEASE_SECONDS)
            attempt.submission.timing.took(
                "wipe ${attempt.players.joinToString { it.name }} into region (${attempt.region.x}, ${attempt.region.z})",
            )
            attempt.session.send(
                Message.LeaseWrapper(
                    Lease(
                        submission = attempt.submit.submission,
                        players = attempt.players,
                        region = attempt.region,
                    ),
                ),
            )
            attempt.fresh.values.forEach(attempt.session::send)
        }
    }

    /** Hands [player]'s [barrier] back under the session's own id, unless it belongs to an attempt that already ended. */
    private fun barrierSeen(
        player: String,
        barrier: Int,
    ) {
        val routed = barriers.answer(barrier.toLong()) ?: return
        val attempt = attemptHolding(player) ?: return
        if (routed.session == attempt.session) {
            routed.session.send(
                Message.PlayerEventWrapper(
                    PlayerEvent(player = player, happened = PlayerEvent.Happened.createBarrierSeen(barrier = routed.id)),
                ),
            )
        }
    }

    private fun left(peer: Peer) {
        when (peer.role) {
            // What it asked gets no answers.
            Role.SESSION -> {
                sessions -= peer
                val unfinished = submissions.values.filter { it.session == peer }
                // A refused session never joined its run, so it leaves nothing in the run's file.
                if (!refused.remove(peer)) abandon(unfinished)
                claims.leave(peer)
                unfinished.forEach { it.forget("its session left") }
                requests.leave(peer)
                barriers.leave(peer)
                lend()
            }

            Role.CLIENT -> {
                clients.firstOrNull { it.peer == peer }?.let {
                    lost(it, "its connection to the pool closed", LossCause.LeftWrapper("its connection to the pool closed"))
                }
            }

            Role.PAPER -> {
                if (peer != shared.peer) return
                shared.peer = null
                act(shared.rules.closed())
            }

            // serve takes no hello of a role this build does not know.
            else -> {}
        }
    }

    /**
     * [session] left. Each attempt it submitted that had not ended, as a killed test JVM leaves them,
     * fails in its run's file, so the run never reads as complete without them.
     */
    private fun abandon(unfinished: List<Submission>) {
        // The game failed, so the attempts it never ran are no failures of their own: the run's file says why it failed.
        if (failure != null) return
        runs.abandoned(
            unfinished.map { it.submit },
            "its test JVM ended before the attempt did; see ${settings.poolLog}",
        )
    }

    /** Starts every attempt whose players are free: Paper claims them in a region no attempt used before. */
    private fun lend() {
        if (failure != null || !booted) return
        val claimed =
            claims.grants().mapNotNull { grant ->
                val submission = submissions[grant.session to SubmissionId(grant.submission)] ?: return@mapNotNull null
                val queued = submission.state as? State.Queued ?: return@mapNotNull null
                queued.together to claim(submission, grant.players)
            }
        claimed.groupBy({ it.first }, { it.second }).values.forEach { group -> group.forEach { it.group = group } }
    }

    /** Paper claims [players] for a new attempt of [submission]: it wipes them and puts them in a region no attempt used before. */
    private fun claim(
        submission: Submission,
        players: List<Player>,
    ): Attempt {
        val id = AttemptId(++nextAttempt)
        val submit = submission.submit
        val claiming = shared.rules.claim(id.value)
        val attempt = Attempt(id, submission, players, claiming.region)
        submission.run(attempt)
        val names = players.joinToString { it.name }
        submission.timing.took("claim $names on ${shared.name}")
        attempts[id.value] = attempt
        PoolLog.line("Attempt $id: ${submit.testId} on $names on ${shared.name} in region (${attempt.region.x}, ${attempt.region.z})")
        act(claiming.todo)
        return attempt
    }

    /** Does what Paper's rules say comes next. */
    private fun act(todo: List<Do>) {
        for (next in todo) {
            when (next) {
                is Do.ToPaper -> toPaper(next)
                is Do.ToPlayers -> toPlayers(next)
                is Do.ToGame -> toGame(next)
            }
        }
    }

    private fun toPaper(next: Do.ToPaper) {
        val message =
            when (next) {
                is Do.RegionsAhead -> {
                    Message.createRegionsAhead(regions = next.regions)
                }

                Do.Step -> {
                    Message.STEPPING
                }

                is Do.Claim -> {
                    attempts[next.attempt]?.let {
                        paceFor(it)
                        Message.createClaim(attempt = it.id.value, players = it.players.map { player -> player.uuid }, region = it.region)
                    }
                }
            }
        message?.let { shared.peer?.send(it) }
    }

    /** Paper grants ticks at [attempt]'s pace from now on. The claims let attempts of one pace at a time run, so no attempt that runs changes pace. */
    private fun paceFor(attempt: Attempt) {
        shared.peer?.send(Message.createPace(millis = attempt.submit.kind.paceMillis))
    }

    private fun toPlayers(next: Do.ToPlayers) {
        when (next) {
            Do.Connect -> clients.forEach(::connect)
            is Do.Free -> clientNamed(next.player)?.let(::free)
            is Do.Lose -> clientLost(next.player, next.cause, LossCause.DroppedWrapper(next.cause))
        }
    }

    private fun toGame(next: Do.ToGame) {
        when (next) {
            Do.Booted -> {
                booted = true
                lend()
            }

            // Paper's own log leads, also once its process ended and left the game's parts.
            is Do.Fail -> {
                val logs = (listOfNotNull(shared.part) + game.parts).distinct().joinToString { it.log.toString() }
                fail("${next.cause}; see $logs", shared.part, next.loss)
            }
        }
    }

    /** [client]'s player serves claims again: a new client in place of a lost one frees it, as does one back from a quit. */
    private fun free(client: Client) {
        if (client.lost) {
            PoolLog.line("The new client of ${client.player.name} steps with ${shared.name}; its player serves claims again.")
            client.lost = false
            claims.letBack(client.player, Out.LOST_CLIENT)
        }
        claims.letBack(client.player, Out.AWAY)
        unpark()
        lend()
    }

    /** [client] joins Paper anew: Paper's rules count it once it joins and steps again. */
    private fun arrive(client: Client) {
        act(shared.rules.arriving(client.player.name))
        connect(client)
    }

    /** Reports into the loop once Paper's boot may have outlived its limit. */
    private fun bootLimit() {
        thread(name = "playtest-pool-paper-boot", isDaemon = true) {
            Thread.sleep(TimeUnit.SECONDS.toMillis(shared.rules.bootSeconds))
            events.put(Event.BootTimedOut)
        }
    }

    private fun seconds(sinceNanos: Long) = "%.2f s".format((System.nanoTime() - sinceNanos) / 1e9)

    /**
     * The submission's attempt goes on with the same players: Paper releases and claims them again, as
     * the next attempt would get them, and the session gets a new lease. Until nothing holds them out,
     * for example hung work of the body before, the attempt waits with its players.
     */
    private fun reclaim(
        session: Peer,
        reclaim: Message.Reclaim,
    ) {
        val attempt = attemptOf(session, reclaim.submission) ?: return
        attempt.submission.park("its session claims its players again for its next body")
        unpark()
    }

    /** Claims again every parked submission whose players nothing holds out. */
    private fun unpark() {
        submissions.values
            .mapNotNull { submission -> (submission.state as? State.Parked)?.let { submission to it.players } }
            .filter { (_, players) -> players.none(claims::isOut) }
            .forEach { (submission, players) -> claim(submission, players) }
    }

    /**
     * The work [event] names hung: the attempt holding its player fails, and the player sits out of every
     * claim until the work ends, so none of it reaches a later attempt. Paper never cancels it.
     */
    private fun workHung(event: PlayerEvent) {
        val work = (event.happened as PlayerEvent.Happened.WorkHungWrapper).value.work
        val attempt = attemptHolding(event.player)
        attempt?.session?.send(Message.PlayerEventWrapper(event))
        val player = clientNamed(event.player)?.player ?: return
        val held = hung.getOrPut(event.player) { HungWork(attempt?.submit?.testId.orEmpty()) }
        held.works += work
        claims.holdOut(player, Out.HUNG_WORK)
    }

    /** Paper is ready to serve attempts, or, with [failure], was not ready within its readiness limit. */
    private fun paperReady(failure: String?) {
        if (failure != null) {
            PoolLog.line("${shared.name} was not ready after ${seconds(shared.bootedAt)}: $failure")
            return act(shared.rules.paperNotReady(failure))
        }
        PoolLog.line("${shared.name} is ready after ${seconds(shared.bootedAt)}")
        act(shared.rules.paperReady())
    }

    /** Work that hung ended; once none still runs, its player comes back, wiped by its next claim. */
    private fun hungEnded(message: Message.HungEnded) {
        val held = hung[message.player] ?: return
        held.works -= message.work
        if (held.works.isNotEmpty()) return
        hung -= message.player
        clientNamed(message.player)?.let { claims.letBack(it.player, Out.HUNG_WORK) }
        unpark()
        lend()
    }

    /** For each case whose hung work never ended, the player it keeps out of the pool. */
    private fun stillOut(): Map<String, String> =
        hung.entries
            .associate { (player, held) ->
                held.testId to
                    "$player stayed out of the pool for the rest of the run: its work ${held.works.joinToString { "\"$it\"" }} never ended."
            }

    /**
     * [attempt]'s lease ran out before its session sent the result, as a session stuck in its body or
     * its test JVM frozen: the attempt fails in its run's file, its players serve the next claims, and
     * the session hears so, which fails what its body waits for. Its result, should it still come, finds
     * no attempt.
     */
    private fun expire(attempt: Attempt) {
        val names = attempt.players.joinToString { it.name }
        val reason = "its lease ran out after $LEASE_SECONDS s while its session still held $names; see ${settings.poolLog}"
        PoolLog.line("Attempt ${attempt.id}: ${attempt.submit.testId} $reason")
        attempt.session.send(playerEvent(attempt.players.first().name, PlayerEvent.Happened.createLeaseExpired(reason = reason)))
        attempt.submission.finish(failed(attempt.submit, TimeUnit.SECONDS.toMillis(LEASE_SECONDS), reason), reason)
    }

    /** A failed result of [submit] the session never sent: [reason] after [durationMillis]. */
    private fun failed(
        submit: Submit,
        durationMillis: Long,
        reason: String,
    ) = Result(
        submission = submit.submission,
        durationMillis = durationMillis,
        failure = reason,
        firstBroken = null,
        steps = listOf(),
        folder = "",
        artifacts = listOf(),
        windows = listOf(),
    )

    /** [attempt] ended for [why], and its players serve the next claims. */
    private fun release(
        attempt: Attempt,
        why: String,
    ) {
        end(attempt, why)
        claims.release(attempt.players)
        lend()
    }

    /**
     * [attempt] ended for [why], the one way every attempt ends: Paper releases the players, so their work
     * no longer holds back ticks. After that, the players' records reach nobody.
     */
    private fun end(
        attempt: Attempt,
        why: String,
    ) {
        shared.peer?.send(Message.createRelease(attempt = attempt.id.value))
        bringBack(attempt)
        attempts.remove(attempt.id.value)
        PoolLog.line("Attempt ${attempt.id} ended: $why")
    }

    /**
     * A game part ended: Paper's rules say what follows Paper's end, a client's is lost and replaced, a
     * display's ends the game. A replaced client's old part ends unheard.
     */
    private fun exited(part: Part) {
        val code = part.process.exitValue()
        if (part === shared.part) return act(shared.rules.exited(code))
        val reason = "${part.name} exited with code $code; see ${part.log}"
        if (part.player == null) return fail(reason, part, LossCause.ExitedWrapper(code))
        clientNamed(part.player)?.takeIf { it.part === part }?.let {
            lost(it, "its process exited with code $code", LossCause.ExitedWrapper(code))
        }
    }

    /**
     * [client] crashed, froze until Paper timed its player out, or left, as [lossCause] says: its attempt fails
     * with [cause] and the lost client's log, Paper already holds back no tick for it, and the pool starts a new
     * client for the player. Until that one is ready, no claim gets the player. An attempt still being
     * claimed goes back in line. A new client lost before it stepped is replaced the same way, so its
     * player never waits for a client that is gone; what Paper reports of the lost one meanwhile changes
     * nothing ([losesNewClient]).
     */
    private fun lost(
        client: Client,
        cause: String,
        lossCause: LossCause,
    ) {
        if ((client.lost && !lossCause.losesNewClient) || failure != null) return
        val name = client.player.name
        client.lost = true
        client.away = null
        client.peer?.close()
        client.peer = null
        // The new client joins Paper.
        act(shared.rules.arriving(name))
        claims.holdOut(client.player, Out.LOST_CLIENT)
        val replaced = game.replaceClient(name)
        client.part?.let { runs.lost(partName(it), lossCause, kept = replaced.lostLog) }
        client.part = replaced.replacement.also(::watch)
        val loss = ClientLoss(cause = lossCause, detail = cause, log = replaced.lostLog.toString())
        PoolLog.line("The client of $name is lost: $cause; see ${loss.log}. A new one starts.")
        attemptHolding(name)?.let { attempt ->
            if (attempt.started) {
                attempt.session.send(playerEvent(name, PlayerEvent.Happened.ClientLostWrapper(loss)))
            } else {
                // Back in line on its own; the attempts beside it get their leases without it.
                attempt.submission.requeue("the client of $name was lost before its lease")
                val rest = attempt.group - attempt
                rest.forEach { it.group = rest }
                lease(rest)
            }
        }
        lend()
    }

    private fun clientLost(
        player: String,
        cause: String,
        loss: LossCause,
    ) {
        clientNamed(player)?.let { lost(it, cause, loss) }
    }

    /** [client] steps with Paper; one that rejoined belongs to its attempt again there. */
    private fun ready(client: Client) {
        act(shared.rules.ready(client.player.name))
        when (client.away) {
            is Away.Joining -> {
                val attempt = attemptHolding(client.player.name) ?: return
                shared.peer?.send(Message.createResume(attempt = attempt.id.value, players = listOf(client.player.uuid)))
            }

            // It steps with Paper again before Paper reported it leaving.
            is Away.Leaving -> {
                client.away = null
            }

            Away.Gone, null -> {}
        }
    }

    /** Lists [part] in the run's file, and reports into the loop once its process ends. */
    private fun watch(part: Part) {
        runs.started(partName(part), partKind(part), part.log)
        thread(name = "playtest-pool-${part.name}", isDaemon = true) { part.process.waitFor().also { events.put(Event.Exited(part)) } }
    }

    private fun clientNamed(name: String): Client? = clients.firstOrNull { it.player.name == name }

    /** The running attempt that holds the player named [name]. */
    private fun attemptHolding(name: String): Attempt? = attempts.values.firstOrNull { it.holds(name) }

    /** The attempt [session] runs for [submission], if it still runs. */
    private fun attemptOf(
        session: Peer,
        submission: Long,
    ): Attempt? = submissions[session to SubmissionId(submission)]?.running

    private fun clientOf(player: String): Client? = clients.firstOrNull { it.player.uuid == player }

    /** What happened to [player], as the message that tells the session holding it. */
    private fun playerEvent(
        player: String,
        happened: PlayerEvent.Happened,
    ): Message = Message.PlayerEventWrapper(PlayerEvent(player = player, happened = happened))

    /** [part] as the run's file names it: after its log, so a replaced client's kept log names the lost one. */
    private fun partName(part: Part): String =
        part.log.fileName
            .toString()
            .removeSuffix(".log")

    private fun partKind(part: Part): PartKind =
        when {
            part === game.paperPart -> PartKind.SHARED_PAPER
            part.player != null -> PartKind.CLIENT
            else -> PartKind.DISPLAY
        }

    /**
     * The game cannot go on, for [reason]: every session hears why, and the game stops. When the loss of
     * [part], for [loss], ended a game that had booted, that loss stopped the run: the attempts that ran
     * are interrupted and the cases still waiting never ran. Before the boot, the game could not run.
     */
    private fun fail(
        reason: String,
        part: Part?,
        loss: LossCause,
    ) {
        if (failure != null) return
        if (part != null) runs.lost(partName(part), loss)
        if (booted && part != null) stop(partName(part), reason) else couldNotRun(reason)
        sessions.forEach { it.send(Message.createRefused(reason = reason)) }
        game.stop()
    }

    /** The loss of the part [part] stopped the booted game, for [reason]. */
    private fun stop(
        part: String,
        reason: String,
    ) {
        failure = reason
        PoolLog.line("The game stopped: $reason")
        val all = submissions.values.toList()
        runs.stopped(
            part,
            interrupted = all.filter { it.state is State.Running || it.state is State.Parked }.map { it.submit },
            notRun = all.filter { it.state is State.Queued }.map { it.submit },
        )
    }

    /** The game cannot serve the run, for [reason]: the pool's log and the run's file say why, also before the game started. */
    private fun couldNotRun(reason: String) {
        failure = reason
        PoolLog.line("The game failed: $reason")
        runs.failed(reason)
    }

    /** Accepts connections until the pool closes its socket on the way out. */
    private fun accept() {
        while (!server.isClosed) {
            val socket =
                try {
                    server.accept()
                } catch (closed: SocketException) {
                    if (server.isClosed) return
                    throw closed
                }
            thread(name = "playtest-pool-peer", isDaemon = true) { serve(socket) }
        }
    }

    private fun serve(socket: Socket) {
        socket.tcpNoDelay = true
        val input = DataInputStream(BufferedInputStream(socket.getInputStream()))
        val hello = (Wire.read(input) as? Message.HelloWrapper)?.value ?: return socket.close()
        if (hello.role.kind == Role.Kind.UNKNOWN) return socket.close()
        val peer = Peer(socket, hello)
        events.put(Event.Joined(peer))
        try {
            while (true) events.put(Event.Received(peer, Wire.read(input)))
        } catch (closed: IOException) {
            PoolLog.line("$peer left: ${closed.message}")
            events.put(Event.Left(peer))
        }
    }

    private companion object {
        /** How long a leased attempt may hold its players before its session sends the result: well over the longest attempt seen. */
        const val LEASE_SECONDS = 300L
    }
}

/** Hands [handle] a message of kind [M]; a dispatch keyed by message kind passes it only messages of that kind. */
private inline fun <reified M : Message> handler(crossinline handle: (Peer, M) -> Unit): (Peer, Message) -> Unit =
    { peer, message -> handle(peer, message as M) }
