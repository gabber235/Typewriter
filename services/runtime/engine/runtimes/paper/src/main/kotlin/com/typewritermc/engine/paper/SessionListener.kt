package com.typewritermc.engine.paper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.identity.SessionSet
import kotlinx.coroutines.suspendCancellableCoroutine
import org.bukkit.entity.Player
import org.bukkit.event.EventHandler
import org.bukkit.event.EventPriority
import org.bukkit.event.HandlerList
import org.bukkit.event.Listener
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.plugin.Plugin
import java.time.Instant

/**
 * The online Minecraft players, each a session of its protagonist with the instant it logged in, kept from Paper's own
 * list and its join and quit events. A join is reported at the lowest priority, before any source of the join decides,
 * so the engine's keeper claims the session on the main thread first and a join handler finds the player held; a quit
 * is reported after every other listener of it, so a quit handler still finds the player held. A player already online
 * when the listener starts keeps its own login instant too, so a reloaded engine never claims a session as newer than a
 * connection made elsewhere since. Changing the set never waits on NATS: a claim only records the session and writes it
 * later, off the tick.
 *
 * Each activation registers the listener and starts the set from the players already online, so an engine reload
 * keeps their sessions without a gap; quiescing unregisters it and leaves the keys to the next activation or to their
 * expiry.
 */
class SessionListener(
    private val plugin: Plugin,
) : SessionSet(),
    Listener,
    RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        // Registering and reading the players on the main thread orders the start before any later join or quit event.
        plugin.onMainThread {
            plugin.server.pluginManager.registerEvents(this, plugin)
            replace(plugin.server.onlinePlayers.associate { it.session to it.connected })
        }
        scope.own { HandlerList.unregisterAll(this) }
    }

    @EventHandler(priority = EventPriority.LOWEST)
    fun onJoin(event: PlayerJoinEvent) = connect(event.player.session, event.player.connected)

    @EventHandler(priority = EventPriority.MONITOR)
    fun onQuit(event: PlayerQuitEvent) = leave(event.player.session)
}

/** Runs [block] on the server's main thread and returns its result. */
private suspend fun <T> Plugin.onMainThread(block: () -> T): T {
    if (server.isPrimaryThread) return block()
    // The main thread delivers it: the block runs in a tick, so the wait is parked on the tick, not work.
    @Suppress("ForbiddenMethodCall/engineWaits")
    return suspendCancellableCoroutine { continuation ->
        val task = server.scheduler.runTask(this, Runnable { continuation.resumeWith(runCatching(block)) })
        continuation.invokeOnCancellation { task.cancel() }
    }
}

/** When the player's connection began: Paper stamps each login before its join event, and keeps it while it lasts. */
private val Player.connected: Instant get() = Instant.ofEpochMilli(lastLogin)
