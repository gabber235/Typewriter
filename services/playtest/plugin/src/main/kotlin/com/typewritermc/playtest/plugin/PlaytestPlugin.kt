package com.typewritermc.playtest.plugin

import com.destroystokyo.paper.event.server.ServerTickEndEvent
import com.typewritermc.playtest.wire.Link
import net.minecraft.commands.Commands
import net.minecraft.server.MinecraftServer
import net.minecraft.server.level.ChunkTrackingView
import org.bukkit.Bukkit
import org.bukkit.Chunk
import org.bukkit.Location
import org.bukkit.World
import org.bukkit.entity.Player
import org.bukkit.event.EventHandler
import org.bukkit.event.Listener
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.plugin.java.JavaPlugin
import org.bukkit.util.Vector
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.Hello
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.Probe
import skirout.harness.v1.wire.Region
import skirout.harness.v1.wire.Request
import skirout.harness.v1.wire.Role
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ThreadPoolExecutor
import kotlin.math.min

/**
 * The framework's side of a Paper the game pool booted: the attempts sharing it and the probes. Paper
 * runs in normal time; every message from the pool runs on the main thread.
 */
class PlaytestPlugin :
    JavaPlugin(),
    Listener {
    private val deliveries = Deliveries(::nothingLeftToSend) { task -> MinecraftServer.getServer().scheduleOnMain(task) }
    private val wipe = Wipe()
    private val probes = Probes()
    private val attempts = Attempts(this)
    private val ground = GroundAhead(this)
    private lateinit var pool: Link

    override fun onEnable() {
        val port = Integer.getInteger("playtest.pool.port", -1)
        check(port >= 0) { "playtest.pool.port is not set: only the game pool runs this plugin" }
        Bukkit.getPluginManager().registerEvents(this, this)
        Bukkit.getPluginManager().registerEvents(probes, this)
        Bukkit.getPluginManager().registerEvents(attempts, this)
        // The first tick runs once the server is done starting and every plugin took its readiness holds, so the pool
        // hears from a Paper whose readiness the next ticks can judge.
        Bukkit.getScheduler().runTask(this, Runnable { connect(port) })
    }

    private fun connect(port: Int) {
        try {
            val name = System.getProperty("playtest.paper.name", "paper")
            pool = Link.open(port, Hello(role = Role.PAPER, name = name), { message -> onMainThread { receive(message) } }, ::poolLost)
            reportReady()
        } catch (unreachable: IOException) {
            poolLost(unreachable)
        }
    }

    /**
     * Tells the pool, once, that this Paper is ready, or that it was not ready within its limit and what it still
     * waited for. Each tick asks again.
     */
    private fun reportReady() {
        val started = System.nanoTime()
        Bukkit.getScheduler().runTaskTimer(
            this,
            { check ->
                val verdict = Readiness.PAPER.verdict(System.nanoTime() - started) ?: return@runTaskTimer
                check.cancel()
                pool.send(Message.createPaperReady(failure = verdict.failure()))
            },
            0,
            1,
        )
    }

    private fun receive(message: Message) {
        when (message) {
            is Message.ClaimWrapper -> {
                claim(message.value)
            }

            is Message.ResumeWrapper -> {
                resume(message.value)
            }

            is Message.ReleaseWrapper -> {
                val attempt = message.value.attempt
                attempts.release(attempt)
                ground.release(attempt)
            }

            is Message.RegionsAheadWrapper -> {
                ground.load(message.value.regions)
            }

            is Message.RequestWrapper -> {
                request(message.value)
            }

            else -> {
                logger.severe("The game pool sent $message, which Paper never receives")
            }
        }
    }

    /** Answers a session's request to Paper: a probe. */
    private fun request(request: Request) {
        val probe =
            (request.ask as? Ask.ProbeWrapper)?.value ?: return logger.severe("The game pool sent $request, which Paper never answers")
        probe(request.id, probe)
    }

    /** Runs the probe; it is done once Paper sent its players' clients all it caused. */
    private fun probe(
        request: Long,
        probe: Probe,
    ) {
        val ids = uuids(probe.players)
        val players = online(ids)
        val failure = players.failure ?: probes.run(players.online, probe.action)
        if (failure == null) {
            deliveries.deliver(ids) { pool.send(reply(request, Answer.createProbeDone(failure = null))) }
        } else {
            pool.send(reply(request, Answer.createProbeDone(failure = failure)))
        }
    }

    /**
     * Gives the attempt its players: they see only one another, lose what earlier probes gave them alone,
     * are wiped (Paper's state here, each plugin's own on the [PlayerWipeEvent]), and stand at the middle of
     * the attempt's region. The claim is done once Paper sent their clients all of it.
     */
    private fun claim(claim: Message.Claim) {
        val attempt = claim.attempt
        val ids = uuids(claim.players)
        val players = online(ids)
        if (players.failure != null) {
            pool.send(Message.createClaimed(attempt = attempt, failure = players.failure))
            return
        }
        attempts.claim(attempt, ids)
        ground.claim(attempt, claim.region)
        probes.forget(players.online)
        for (player in players.online) {
            wipe.wipe(player)
            Bukkit.getPluginManager().callEvent(PlayerWipeEvent(player))
        }
        val middle = middle(players.online.first().world, claim.region)
        for (player in players.online) {
            player.velocity = Vector()
            player.fallDistance = 0f
            player.teleport(middle)
        }
        deliveries.deliver(ids) { pool.send(Message.createClaimed(attempt = attempt, failure = null)) }
    }

    /**
     * Gives the attempt its players again after an away player of it joined again: as a claim does, but
     * without the wipe or the move, so they keep what Paper loaded for them. Resumed once Paper sent their
     * clients all it holds for them.
     */
    private fun resume(resume: Message.Resume) {
        val attempt = resume.attempt
        val ids = uuids(resume.players)
        val players = online(ids)
        if (players.failure != null) {
            pool.send(Message.createResumed(attempt = attempt, failure = players.failure))
            return
        }
        attempts.claim(attempt, ids)
        deliveries.deliver(ids) { pool.send(Message.createResumed(attempt = attempt, failure = null)) }
    }

    /**
     * A player left: its client crashed, froze until Paper timed it out, or its attempt sent it away as a
     * person quits. The pool, which knows which, replaces a lost client.
     */
    @EventHandler
    fun onQuit(event: PlayerQuitEvent) {
        val player = event.player
        deliveries.lose(player.uniqueId)
        if (::pool.isInitialized) pool.send(Message.createPlayerLeft(player = player.name, reason = event.reason.name))
    }

    @EventHandler
    fun onTickEnd(
        @Suppress("UNUSED_PARAMETER") event: ServerTickEndEvent,
    ) {
        deliveries.tickEnded()
    }

    /** The pool is gone, so this Paper serves nobody: it halts at once. */
    private fun poolLost(cause: IOException) {
        logger.severe("Lost the game pool (${cause.message}); halting.")
        Runtime.getRuntime().halt(1)
    }
}

private fun reply(
    request: Long,
    answer: Answer,
): Message = Message.createReply(request = request, answer = answer)

/** Where a claim puts the attempt's players: on the ground at the middle of the region. */
private fun middle(
    world: World,
    region: Region,
): Location = Location(world, region.x + 0.5, (world.getHighestBlockYAt(region.x, region.z) + 1).toDouble(), region.z + 0.5)

/** The players the wire names by their UUID's text. */
private fun uuids(ids: List<String>): List<UUID> = ids.map(UUID::fromString)

private data class Online(
    val online: List<Player>,
    val failure: String?,
)

private fun online(ids: List<UUID>): Online {
    val online = ArrayList<Player>(ids.size)
    for (id in ids) {
        val player = Bukkit.getPlayer(id) ?: return Online(listOf(), "the player $id is not online")
        online.add(player)
    }
    return Online(online.toList(), null)
}

/**
 * Whether Paper has sent the player everything the client shows: every chunk the client draws, the
 * ring of neighbours it needs before it meshes them, and the command tree, which Paper builds on a pool
 * of its own and sends from a task that pool queues on the main thread once done. The client draws as
 * far as the lower of its own render distance and the radius Paper sends it; Paper may send chunks
 * further out, nearest first, which the client never draws.
 */
private fun nothingLeftToSend(id: UUID): Boolean {
    val player = Bukkit.getPlayer(id) ?: return true
    val commands = Commands.COMMAND_SENDING_POOL as ThreadPoolExecutor
    if (commands.activeCount > 0 || !commands.queue.isEmpty()) return false
    // The client's effective render distance: Options.getEffectiveRenderDistance caps its own by the radius Paper sends.
    val radius = min(player.sendViewDistance, player.clientViewDistance)
    val centerX = player.location.blockX shr 4
    val centerZ = player.location.blockZ shr 4
    // With neighbours, the view holds every chunk the client draws and the 8 around each, which it needs to mesh one.
    for (x in centerX - radius - 1..centerX + radius + 1) {
        for (z in centerZ - radius - 1..centerZ + radius + 1) {
            if (ChunkTrackingView.isWithinDistance(centerX, centerZ, radius, x, z, true) &&
                !player.isChunkSent(Chunk.getChunkKey(x, z))
            ) {
                return false
            }
        }
    }
    return true
}

private fun onMainThread(task: () -> Unit) {
    if (Bukkit.isPrimaryThread()) task() else MinecraftServer.getServer().execute(task)
}
