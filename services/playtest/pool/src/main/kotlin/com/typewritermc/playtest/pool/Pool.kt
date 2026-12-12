package com.typewritermc.playtest.pool

import com.typewritermc.playtest.launch.PoolFile
import com.typewritermc.playtest.pool.PaperLife.Do
import com.typewritermc.playtest.wire.Wire
import skirout.harness.v1.test_run.LossCause
import skirout.harness.v1.test_run.PartKind
import skirout.harness.v1.test_run.Step
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.ClientLoss
import skirout.harness.v1.wire.Lease
import skirout.harness.v1.wire.Message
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

/** How often the pool looks again at the files Paper awaits. */
private const val READY_POLL_MILLIS = 100L

/**
 * The pool's single loop: every connection and process reports into one queue, and only this loop
 * touches the pool's state. It boots the game, runs the submitted attempts one at a time in the order
 * they came, each on the pool's first players it claims, wiped and in a region of its own, routes the
 * attempt's messages, and stops once the build ends its run.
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

        /** Paper is ready to serve attempts, or, with [failure], was not ready within its readiness limit. */
        data class PaperReady(
            val failure: String?,
        ) : Event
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
     * then the session gets the lease and the records the clients sent since their reset.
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

        /** Whether it holds the player named [name]. */
        fun holds(name: String) = players.any { it.name == name }
    }

    /**
     * One attempt a session submitted, from its submit until it finishes, across every body it runs. It
     * keeps the pool's steps for its run file.
     */
    private class Submission(
        val session: Peer,
        val submit: Submit,
        val count: Int,
    ) {
        val id = SubmissionId(submit.submission)
        val timing = Timing(System.currentTimeMillis())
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
    private val claims = Claims(clients.map { it.player })

    /** Sessions the pool refused as they joined: what they still send is dropped until they leave. */
    private val refused = mutableSetOf<Peer>()

    /** The sessions connected now; the run ends complete only once every one of them left. */
    private val sessions = mutableSetOf<Peer>()

    /** Whether the build ended the run. */
    private var stopped = false

    // The submissions waiting for their attempt, in the order their sessions submitted them.
    private val queue = ArrayDeque<Submission>()

    // The run's file is written as the pool takes up the run.
    private val runs = RunRecords(settings.run.id, settings.run.file, settings.run.logs, settings.run.policy)

    // The one attempt that runs now, from its claim until it ends.
    private var running: Attempt? = null
    private val requests = Routes<Peer, Long>()
    private lateinit var game: Game
    private lateinit var paper: Server
    private lateinit var readiness: PaperReadiness
    private var failure: String? = null

    private var nextAttempt = 0L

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
                readiness = PaperReadiness(settings.paperAdditions.awaited())
                Game.start(settings, server.localPort, clients.map { it.player.name })
            } catch (cannot: IOException) {
                throw couldNotStart(cannot)
            } catch (cannot: IllegalStateException) {
                throw couldNotStart(cannot)
            }
        runs.started("pool", PartKind.POOL, settings.poolLog)
        paper = Server(game.paper, PaperLife(game.paper.name, clients.map { it.player.name }.toSet()))
        paper.part = game.paperPart
        paper.bootedAt = startedAt
        game.parts.forEach { part ->
            watch(part)
            clients.firstOrNull { it.player.name == part.player }?.part = part
        }
        bootLimit()
        try {
            while (!stopped) handle(events.take())
            // The build's tests all ended, unless the build died: a session still connected leaves the run cut short.
            if (sessions.isEmpty()) runs.finished()
            server.close()
        } finally {
            game.stop()
        }
    }

    /** The build ends the run: the pool stops once the events before this one are handled. */
    fun stop() = events.put(Event.Stop)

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
                act(paper.rules.bootTimedOut())
            }

            is Event.PaperReady -> {
                paperReady(event.failure)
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
                if (peer.hello.name != paper.name) return peer.close()
                paper.peer = peer
                PoolLog.line("${paper.name} connected after ${seconds(paper.bootedAt)}")
                act(paper.rules.connected())
                awaitReady()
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

    /** Sends [client] to Paper once both are connected to the pool and Paper is ready. */
    private fun connect(client: Client) {
        if (paper.peer == null || !paper.rules.mayJoin()) return
        client.peer?.send(Message.createConnect(host = "127.0.0.1", port = paper.port))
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
                if (peer == paper.peer) fromPaper(message)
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
            Message.Kind.SUBMIT_WRAPPER to handler<Message.SubmitWrapper> { session, it -> submit(session, it.value) },
            Message.Kind.END_CONST to { session, _ -> session.send(Message.ENDED) },
            Message.Kind.RECLAIM_WRAPPER to handler<Message.ReclaimWrapper> { session, it -> reclaim(session, it.value) },
            Message.Kind.QUIT_WRAPPER to handler<Message.QuitWrapper> { session, it -> quit(session, it.value) },
            Message.Kind.REJOIN_WRAPPER to handler<Message.RejoinWrapper> { session, it -> rejoin(session, it.value) },
            Message.Kind.RESULT_WRAPPER to handler<Message.ResultWrapper> { session, it -> result(session, it.value) },
            Message.Kind.CONCLUDED_WRAPPER to
                handler<Message.ConcludedWrapper> {
                    _,
                    it,
                    ->
                    it.value.let { c -> runs.concluded(c.testId, c.conclusion) }
                },
        )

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
        runs.record(attempt.submit, result, attempt.submission.timing.steps)
        release(attempt, "its session sent its result")
    }

    /** Queues [submit] behind every attempt submitted before it, or declines it at once when the pool could never serve it. */
    private fun submit(
        session: Peer,
        submit: Submit,
    ) {
        val count =
            try {
                claims.count(submit.players)
            } catch (unservable: IllegalArgumentException) {
                val reason = "${submit.requirement} cannot run here: ${unservable.message}"
                session.send(Message.createDeclined(submission = submit.submission, reason = reason))
                runs.record(submit, failed(submit, 0, reason))
                return
            }
        queue.addLast(Submission(session, submit, count))
        lend()
    }

    /**
     * What a session sends the game for its attempt's players: probes for Paper, inputs and anchors for
     * their clients. A message naming a player the session's attempt does not hold reaches neither.
     */
    private fun toGame(
        session: Peer,
        message: Message,
    ) {
        val named = playersNamedBy(message)
        if (named == null) return PoolLog.line("$session sent ${message.kind}, which a session never sends")
        if (named.isEmpty() || !named.all { holds(session, it) }) return
        when (message) {
            is Message.RequestWrapper -> {
                val request = message.value
                val ask = request.ask
                if (ask is Ask.ClientWrapper) {
                    route(
                        clientOf(ask.value.player)?.peer,
                        session,
                        request,
                    )
                } else {
                    route(paper.peer, session, request)
                }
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
            else -> null
        }

    /** The players [ask] acts on, or null for an ask this build does not know. */
    private fun playersAskedOf(ask: Ask): List<String>? =
        when (ask) {
            is Ask.ClientWrapper -> {
                listOf(ask.value.player)
            }

            is Ask.ProbeWrapper -> {
                ask.value.players
            }

            is Ask.AnchorWrapper -> {
                listOf(ask.value.player)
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
    ): Attempt? = running?.takeIf { attempt -> attempt.session == session && attempt.started && attempt.players.any { it.uuid == player } }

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
        when (val meaning = client?.away.left(left.reason)) {
            is Away.Left.QuitDone -> {
                client?.away = Away.Gone
                attemptHolding(left.player)?.session?.send(Message.createReply(request = meaning.request, answer = Answer.QUIT_DONE))
            }

            Away.Left.ComeBack -> {
                client?.let(::comeBack)
            }

            is Away.Left.Lost -> {
                clientLost(left.player, "its player left Paper (${left.reason.lowercase()})", meaning.cause)
            }
        }
    }

    /** [client], away since its attempt ended, joins Paper again; its player serves claims once it is ready there. */
    private fun comeBack(client: Client) {
        client.away = null
        arrive(client)
    }

    /**
     * [attempt] ends with players it sent away: each sits out of every claim until its client is ready on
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
                running?.takeIf { it.id.value == message.value.attempt }?.let { claimed(it, message.value.failure) }
            }

            is Message.ResumedWrapper -> {
                resumed(message.value)
            }

            else -> {
                aboutPlayers(message)
            }
        }
    }

    /** What Paper says about its players: their leaving. */
    private fun aboutPlayers(message: Message) {
        when (message) {
            is Message.PlayerLeftWrapper -> playerLeft(message.value)
            else -> PoolLog.line("${paper.name} sent ${message.kind}, which Paper never sends")
        }
    }

    /** Paper took back a player that rejoined its attempt, or could not. */
    private fun resumed(message: Message.Resumed) {
        val attempt = running?.takeIf { it.id.value == message.attempt } ?: return
        val client = attempt.players.mapNotNull { clientOf(it.uuid) }.firstOrNull { it.away is Away.Joining } ?: return
        val joining = client.away as Away.Joining
        client.away = null
        val failure = message.failure?.let { "${paper.name} could not take it back: $it" }
        val answer = Answer.createRejoined(failure = failure)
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
            else -> PoolLog.line("$name sent ${happened.kind}, which a client never sends")
        }
    }

    /** [client] lost Paper without being told to leave. */
    private fun disconnected(
        client: Client,
        message: Message.Disconnected,
    ) {
        PoolLog.line("The client of ${client.player.name} dropped off ${paper.name}: ${message.reason}")
        act(paper.rules.dropped(client.player.name, message.reason))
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
            val cause = "${paper.name} could not claim $names: $failure"
            return act(paper.rules.failed(cause))
        }
        attempt.players.forEach { clientOf(it.uuid)?.peer?.send(Message.RESET) }
    }

    /** One client of [attempt] reset. */
    private fun reset(
        attempt: Attempt,
        player: String,
    ) {
        attempt.reset += player
        if (attempt.started || attempt.reset.size < attempt.players.size) return
        // Every client reset: the session gets its lease and each client's fresh record.
        attempt.started = true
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

    private fun left(peer: Peer) {
        when (peer.role) {
            // What it asked gets no answers.
            Role.SESSION -> {
                sessions -= peer
                val attempt = running?.takeIf { it.session == peer }
                val unfinished = listOfNotNull(attempt?.submission) + queue.filter { it.session == peer }
                // A refused session never joined its run, so it leaves nothing in the run's file.
                if (!refused.remove(peer)) abandon(unfinished)
                queue.removeAll { it.session == peer }
                requests.leave(peer)
                attempt?.let { release(it, "its session left") } ?: lend()
            }

            Role.CLIENT -> {
                clients.firstOrNull { it.peer == peer }?.let {
                    lost(it, "its connection to the pool closed", LossCause.LeftWrapper("its connection to the pool closed"))
                }
            }

            Role.PAPER -> {
                if (peer != paper.peer) return
                paper.peer = null
                act(paper.rules.closed())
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

    /**
     * Starts the next attempt once none runs and the players it claims are free: Paper claims the pool's
     * first players, as many as it claims, in a region no attempt used before.
     */
    private fun lend() {
        if (failure != null || !booted || running != null) return
        val submission = queue.firstOrNull() ?: return
        val players = claims.take(submission.count) ?: return
        queue.removeFirst()
        claim(submission, players)
    }

    /** Paper claims [players] for a new attempt of [submission]: it wipes them and puts them in a region no attempt used before. */
    private fun claim(
        submission: Submission,
        players: List<Player>,
    ) {
        val id = AttemptId(++nextAttempt)
        val claiming = paper.rules.claim(id.value)
        val attempt = Attempt(id, submission, players, claiming.region)
        running = attempt
        val names = players.joinToString { it.name }
        submission.timing.took("claim $names on ${paper.name}")
        PoolLog.line(
            "Attempt $id: ${submission.submit.testId} on $names on ${paper.name} in region (${attempt.region.x}, ${attempt.region.z})",
        )
        act(claiming.todo)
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

                is Do.Claim -> {
                    running?.takeIf { it.id.value == next.attempt }?.let {
                        Message.createClaim(attempt = it.id.value, players = it.players.map { player -> player.uuid }, region = it.region)
                    }
                }
            }
        message?.let { paper.peer?.send(it) }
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
                val logs = (listOfNotNull(paper.part) + game.parts).distinct().joinToString { it.log.toString() }
                fail("${next.cause}; see $logs", paper.part, next.loss)
            }
        }
    }

    /** [client]'s player serves claims again: a new client in place of a lost one frees it, as does one back from a quit. */
    private fun free(client: Client) {
        if (client.lost) {
            PoolLog.line("The new client of ${client.player.name} is ready on ${paper.name}; its player serves claims again.")
            client.lost = false
            claims.letBack(client.player, Out.LOST_CLIENT)
        }
        claims.letBack(client.player, Out.AWAY)
        lend()
    }

    /** [client] joins Paper anew: Paper's rules count it once it is ready again. */
    private fun arrive(client: Client) {
        act(paper.rules.arriving(client.player.name))
        connect(client)
    }

    /** Reports into the loop once Paper's boot may have outlived its limit. */
    private fun bootLimit() {
        thread(name = "playtest-pool-paper-boot", isDaemon = true) {
            Thread.sleep(TimeUnit.SECONDS.toMillis(PaperLife.BOOT_SECONDS))
            events.put(Event.BootTimedOut)
        }
    }

    /** Reports into the loop once Paper is ready, or once its readiness limit, counted from now, ran out. */
    private fun awaitReady() {
        val connected = System.nanoTime()
        thread(name = "playtest-pool-paper-ready", isDaemon = true) {
            while (true) {
                val verdict = readiness.verdict(System.nanoTime() - connected)
                if (verdict != null) return@thread events.put(Event.PaperReady(verdict.failure))
                Thread.sleep(READY_POLL_MILLIS)
            }
        }
    }

    private fun seconds(sinceNanos: Long) = "%.2f s".format((System.nanoTime() - sinceNanos) / 1e9)

    /**
     * The submission's attempt goes on with the same players: Paper releases and claims them again, as
     * the next attempt would get them, and the session gets a new lease. It goes first in line, so it gets
     * the same players, the pool's first, once they are free.
     */
    private fun reclaim(
        session: Peer,
        reclaim: Message.Reclaim,
    ) {
        val attempt = attemptOf(session, reclaim.submission) ?: return
        queue.addFirst(attempt.submission)
        release(attempt, "its session claims its players again for its next body")
    }

    /** Paper is ready to serve attempts, or, with [failure], was not ready within its readiness limit. */
    private fun paperReady(failure: String?) {
        if (failure != null) {
            PoolLog.line("${paper.name} was not ready after ${seconds(paper.bootedAt)}: $failure")
            return act(paper.rules.paperNotReady(failure))
        }
        PoolLog.line("${paper.name} is ready after ${seconds(paper.bootedAt)}")
        act(paper.rules.paperReady())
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
    )

    /** [attempt] ended for [why], and the next attempt may start. */
    private fun release(
        attempt: Attempt,
        why: String,
    ) {
        end(attempt, why)
        lend()
    }

    /**
     * [attempt] ended for [why], the one way every attempt ends: Paper releases the players. After that,
     * the players' records reach nobody.
     */
    private fun end(
        attempt: Attempt,
        why: String,
    ) {
        paper.peer?.send(Message.createRelease(attempt = attempt.id.value))
        bringBack(attempt)
        if (running === attempt) running = null
        PoolLog.line("Attempt ${attempt.id} ended: $why")
    }

    /**
     * A game part ended: Paper's rules say what follows Paper's end, a client's is lost and replaced, a
     * display's ends the game. A replaced client's old part ends unheard.
     */
    private fun exited(part: Part) {
        val code = part.process.exitValue()
        if (part === paper.part) return act(paper.rules.exited(code))
        val reason = "${part.name} exited with code $code; see ${part.log}"
        if (part.player == null) return fail(reason, part, LossCause.ExitedWrapper(code))
        clientNamed(part.player)?.takeIf { it.part === part }?.let {
            lost(it, "its process exited with code $code", LossCause.ExitedWrapper(code))
        }
    }

    /**
     * [client] crashed, froze until Paper timed its player out, or left, as [lossCause] says: its attempt fails
     * with [cause] and the lost client's log, and the pool starts a new client for the player. Until that
     * one is ready, no claim gets the player. An attempt still being claimed goes first in line again. A
     * new client lost before it was ready is replaced the same way, so its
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
        act(paper.rules.arriving(name))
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
                // First in line again; it runs once the new client is ready.
                queue.addFirst(attempt.submission)
                end(attempt, "the client of $name was lost before its lease")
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

    /** [client] is ready on Paper; one that rejoined belongs to its attempt again there. */
    private fun ready(client: Client) {
        act(paper.rules.ready(client.player.name))
        when (client.away) {
            is Away.Joining -> {
                val attempt = attemptHolding(client.player.name) ?: return
                paper.peer?.send(Message.createResume(attempt = attempt.id.value, players = listOf(client.player.uuid)))
            }

            // It is ready on Paper again before Paper reported it leaving.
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

    /** The running attempt, if it holds the player named [name]. */
    private fun attemptHolding(name: String): Attempt? = running?.takeIf { it.holds(name) }

    /** The attempt [session] runs for [submission], if it runs now. */
    private fun attemptOf(
        session: Peer,
        submission: Long,
    ): Attempt? = running?.takeIf { it.session == session && it.submission.id == SubmissionId(submission) }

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
            part === game.paperPart -> PartKind.PAPER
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
        runs.stopped(
            part,
            interrupted = listOfNotNull(running?.submit),
            notRun = queue.map { it.submit },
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
}

/** Hands [handle] a message of kind [M]; a dispatch keyed by message kind passes it only messages of that kind. */
private inline fun <reified M : Message> handler(crossinline handle: (Peer, M) -> Unit): (Peer, Message) -> Unit =
    { peer, message -> handle(peer, message as M) }
