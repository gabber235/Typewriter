package com.typewritermc.engine.paper

import com.typewritermc.events.EventKey
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Sink
import com.typewritermc.identity.Protagonist
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import org.bukkit.Location
import org.bukkit.Server
import org.bukkit.event.Event
import org.bukkit.event.Listener
import org.bukkit.event.block.BlockBreakEvent
import org.bukkit.event.player.PlayerRespawnEvent
import org.bukkit.plugin.EventExecutor
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.PluginManager
import java.time.Instant
import java.util.UUID
import com.typewritermc.events.Event as TypewriterEvent

private data class Broke(
    val protagonist: Protagonist,
) : TypewriterEvent

private data class Respawned(
    val protagonist: Protagonist,
) : TypewriterEvent

/** What a source made of Paper's events tells beside each event. */
val PaperEventsTest by testSuite {
    val alex = loggedIn(UUID.fromString("ec561538-f3fd-461d-aff5-086b22154bce"), Instant.EPOCH)

    test("a player is the origin of what they do, such as breaking a block, and not of what happens to them, such as a respawn") {
        val listeners = mutableListOf<(Event) -> Unit>()
        val origins = mutableListOf<Pair<TypewriterEvent, Origin?>>()
        PaperEvents(pluginOf(listeners)).use { paper ->
            paper
                .source(BlockBreakEvent::class, Broke::class, { player }, causedBy = { player }) { Broke(player.protagonist) }
                .open(noting(origins))
                .changed(setOf(EventKey(alex.protagonist, Unit)), emptySet())
            paper
                .playerSource(PlayerRespawnEvent::class, Respawned::class) { Respawned(player.protagonist) }
                .open(noting(origins))
                .changed(setOf(EventKey(alex.protagonist, Unit)), emptySet())

            val respawn =
                PlayerRespawnEvent(alex, Location(null, 0.0, 0.0, 0.0), false, false, false, PlayerRespawnEvent.RespawnReason.DEATH)
            for (raised in listOf(BlockBreakEvent(silentBlock(), alex), respawn)) listeners.forEach { it(raised) }
        }

        origins shouldContainExactly
            listOf(
                Broke(alex.protagonist) to Origin(alex.session, alex.protagonist.principal),
                Respawned(alex.protagonist) to null,
            )
    }
}

private fun <E : TypewriterEvent> noting(origins: MutableList<Pair<TypewriterEvent, Origin?>>) =
    object : Sink<E> {
        override fun decide(
            event: E,
            origin: Origin?,
            apply: (Outcome<E>) -> Unit,
        ) {
            origins += event to origin
        }
    }

/** A plugin whose server raises each event to all of [listeners]. */
private fun pluginOf(listeners: MutableList<(Event) -> Unit>): Plugin {
    val manager =
        standIn<PluginManager>("plugin manager") { method, arguments ->
            check(method == "registerEvent") { "The plugin manager answers no $method" }
            val (listener, executor) = arguments[1] as Listener to arguments[3] as EventExecutor
            listeners.add { executor.execute(listener, it) }
        }
    val server = standIn<Server>("server") { _, _ -> manager }
    return standIn("plugin") { _, _ -> server }
}
