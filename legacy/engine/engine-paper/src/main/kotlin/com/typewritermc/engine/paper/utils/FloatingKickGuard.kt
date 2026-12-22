package com.typewritermc.engine.paper.utils

import lirand.api.extensions.server.registerEvents
import org.bukkit.entity.Player
import org.bukkit.event.EventHandler
import org.bukkit.event.EventPriority
import org.bukkit.event.Listener
import org.bukkit.event.player.PlayerKickEvent
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.plugin.Plugin
import org.koin.core.component.KoinComponent
import org.koin.core.component.inject
import org.koin.java.KoinJavaComponent
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/** The number of ticks vanilla lets a player float before kicking them. */
internal const val FLOATING_KICK_GRACE_TICKS = 80

/**
 * Cancels the floating kick for players held in the air by [sendFakeFlight].
 *
 * The server does not know about the faked flight, so it tries to kick the player every tick once
 * they have floated for too long. After they are teleported to the ground it keeps trying until it
 * handles their next movement packet, which takes at least one round trip. The kick is therefore
 * still cancelled for [FLOATING_KICK_GRACE_TICKS] after the last hold is released.
 */
class FloatingKickGuard(private val currentTick: () -> Int = { server.currentTick }) : Listener, KoinComponent {
    private val plugin: Plugin by inject()
    private val guarded = ConcurrentHashMap<UUID, GuardedPlayer>()

    /** Call once while the plugin enables. */
    fun initialize() {
        plugin.registerEvents(this)
    }

    /** A player can have several holds. The grace starts when the last one is released. */
    fun hold(player: Player): FloatingKickHold {
        val hold = FloatingKickHold(this, player.uniqueId)
        guarded.compute(player.uniqueId) { _, current ->
            GuardedPlayer(current?.holds.orEmpty() + hold, currentTick())
        }
        return hold
    }

    internal fun release(hold: FloatingKickHold) {
        guarded.computeIfPresent(hold.playerId) { _, current ->
            if (hold !in current.holds) return@computeIfPresent current
            GuardedPlayer(current.holds - hold, currentTick())
        }
    }

    @EventHandler(priority = EventPriority.HIGHEST)
    fun onKick(event: PlayerKickEvent) {
        if (event.cause != PlayerKickEvent.Cause.FLYING_PLAYER) return
        val guardedPlayer = guarded[event.player.uniqueId] ?: return
        if (guardedPlayer.holds.isEmpty() && currentTick() - guardedPlayer.changedAt > FLOATING_KICK_GRACE_TICKS) return
        event.isCancelled = true
    }

    @EventHandler(priority = EventPriority.MONITOR)
    fun onQuit(event: PlayerQuitEvent) {
        guarded.remove(event.player.uniqueId)
    }

    private class GuardedPlayer(val holds: Set<FloatingKickHold>, val changedAt: Int)
}

/** Cancels the floating kick of one player until it is released. Taken with [holdFloatingKick]. */
class FloatingKickHold internal constructor(private val guard: FloatingKickGuard, internal val playerId: UUID) {
    /** Call this after teleporting the player to their final position. */
    fun release() = guard.release(this)
}

/** Call this before [sendFakeFlight], and release the hold after [sendRealAbilities]. */
fun Player.holdFloatingKick(): FloatingKickHold =
    KoinJavaComponent.get<FloatingKickGuard>(FloatingKickGuard::class.java).hold(this)
