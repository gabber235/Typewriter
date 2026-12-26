package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.player.ActionResult
import com.typewritermc.engine.minecraft.player.CanBurn
import com.typewritermc.engine.minecraft.player.CanMove
import com.typewritermc.engine.minecraft.space.HasRotation
import com.typewritermc.engine.minecraft.space.Vec3
import com.typewritermc.engine.minecraft.space.WorldPoint
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.future.await
import org.bukkit.NamespacedKey
import org.bukkit.World
import org.bukkit.entity.Player
import org.bukkit.event.EventPriority
import org.bukkit.event.HandlerList
import org.bukkit.event.Listener
import org.bukkit.event.player.PlayerTeleportEvent.TeleportCause
import org.bukkit.event.player.PlayerVelocityEvent
import org.bukkit.plugin.Plugin
import org.bukkit.util.Vector
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import org.bukkit.Location as BukkitLocation

/** Moves and burns [player] on the server's main thread, whichever thread asks. */
internal class PaperBody(
    private val player: Player,
    private val plugin: Plugin,
) : CanMove,
    CanBurn {
    override suspend fun teleport(to: WorldPoint): ActionResult =
        plugin
            .onMainThread<suspend () -> ActionResult> {
                val world = NamespacedKey.fromString(to.world.key)?.let { plugin.server.getWorld(it) }
                val refusal = player.unable() ?: unreachable(to, world)
                if (refusal != null) return@onMainThread { refusal }
                val own = player.location
                val facing = to as? HasRotation
                val target = BukkitLocation(world, to.x, to.y, to.z, facing?.yaw ?: own.yaw, facing?.pitch ?: own.pitch)
                val trip = player.teleportAsync(target, TeleportCause.PLUGIN)
                suspend {
                    // Paper completes teleportAsync after the destination chunk loads and the move succeeds or is cancelled.
                    @Suppress("ForbiddenMethodCall/engineWaits")
                    val arrived = trip.await()
                    // The player can leave while Paper loads the place.
                    plugin.onMainThread { outcome(player.isConnected, arrived, "Something stopped the teleport.") }
                }
            }.invoke()

    /** Why nobody can go [to] a place in [world], or null when they can. */
    private fun unreachable(
        to: WorldPoint,
        world: World?,
    ): ActionResult.Refused? =
        if (world == null) {
            ActionResult.Refused("That place is not on this server.")
        } else {
            to.outside(world.minHeight)?.let(ActionResult::Refused)
        }

    /**
     * Setting a velocity only marks the player. Paper sends it to their client later, and any plugin can stop that. So
     * this waits until Paper says which of the two happened.
     */
    override suspend fun push(velocity: Vec3): ActionResult {
        val sent = CompletableDeferred<Boolean>()
        val started =
            change {
                val moving = player.velocity.pushed(velocity) ?: return@change ActionResult.Refused("That push is too strong.")
                reportVelocity(sent)
                player.velocity = moving
                ActionResult.Done
            }
        if (started is ActionResult.Refused) return started
        // Paper decides within two ticks, and a task on the main thread ends the wait when it does not.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val went = sent.await()
        return plugin.onMainThread { outcome(player.isConnected, went, "Something stopped the push.") }
    }

    /** Completes [sent] with whether Paper sent the player the velocity they get now. Call it on the main thread. */
    private fun reportVelocity(sent: CompletableDeferred<Boolean>) {
        val listener = object : Listener {}
        plugin.server.pluginManager.registerEvent(
            PlayerVelocityEvent::class.java,
            listener,
            EventPriority.MONITOR,
            { _, event -> if (event is PlayerVelocityEvent && event.player.uniqueId == player.uniqueId) sent.complete(!event.isCancelled) },
            plugin,
            false,
        )
        // Paper raises the event while it tracks entities, in this tick or the next. A player who left gets none.
        plugin.server.scheduler.runTaskLater(
            plugin,
            Runnable {
                HandlerList.unregisterAll(listener)
                sent.complete(false)
            },
            VELOCITY_TICKS,
        )
    }

    override suspend fun burn(duration: Duration): ActionResult =
        change {
            val ticks = duration.fireTicks ?: return@change ActionResult.Refused("A fire cannot burn for less than no time.")
            player.fireTicks = ticks
            ActionResult.Done
        }

    private suspend fun change(block: () -> ActionResult): ActionResult = plugin.onMainThread { player.unable() ?: block() }
}

/** By this many ticks after a velocity was set, Paper has sent it or dropped it. */
private const val VELOCITY_TICKS = 2L

/** Minecraft takes nobody further out than this on either horizontal axis, whatever the size of the world. */
private const val HORIZONTAL_LIMIT = 30_000_000.0

/** Minecraft takes nobody higher than this. The highest block lies far below it. */
private const val VERTICAL_LIMIT = 20_000_000.0

/**
 * Why nobody can go to this point of a world whose lowest block is at [minHeight], or null when they can. Above the
 * highest block is fine, since a player can fall from there.
 */
internal fun WorldPoint.outside(minHeight: Int): String? =
    when {
        abs(x) >= HORIZONTAL_LIMIT || abs(z) >= HORIZONTAL_LIMIT -> "That place is beyond the edge of the world."
        y < minHeight -> "That place is below the world."
        y >= VERTICAL_LIMIT -> "That place is too high."
        else -> null
    }

/**
 * What an action came to that Paper finished later, where [went] is whether Paper let it happen and [stopped] is what to
 * say when it did not. Nothing was done for a player who left in the meantime.
 */
internal fun outcome(
    connected: Boolean,
    went: Boolean,
    stopped: String,
): ActionResult =
    when {
        !connected -> GONE
        went -> ActionResult.Done
        else -> ActionResult.Refused(stopped)
    }

internal val GONE = ActionResult.Refused("The player is not on this server any more.")

/** Why nothing can be done to this player now, or null when something can. */
internal fun Player.unable(): ActionResult.Refused? =
    when {
        !isConnected -> GONE
        isDead -> ActionResult.Refused("That cannot happen while you are dead.")
        else -> null
    }

private val TICK = 50.milliseconds

/** The ticks this lasts, a started tick included. */
internal val Duration.wholeTicks: Int get() = ceil(this / TICK).toInt()

/** The ticks a fire burns to last this long, or null when it is negative. */
internal val Duration.fireTicks: Int? get() = if (isNegative()) null else wholeTicks

/** This velocity with [by] added, or null when that is too large for a number. */
internal fun Vector.pushed(by: Vec3): Vector? = clone().add(by.bukkit).takeIf { it.x.isFinite() && it.y.isFinite() && it.z.isFinite() }
