package com.typewritermc.basic.entries.event

import com.typewritermc.core.books.pages.Colors
import com.typewritermc.core.entries.Query
import com.typewritermc.core.entries.Ref
import com.typewritermc.engine.paper.entry.TriggerableEntry
import com.typewritermc.core.extension.annotations.Entry
import com.typewritermc.core.extension.annotations.EntryListener
import com.typewritermc.core.interaction.context
import com.typewritermc.engine.paper.entry.*
import com.typewritermc.engine.paper.entry.entries.EventEntry
import com.typewritermc.engine.paper.logger
import com.typewritermc.engine.paper.utils.blockServerThread
import org.bukkit.event.player.PlayerQuitEvent
import kotlin.time.Duration.Companion.seconds

private val QUIT_TRIGGER_TIMEOUT = 2.seconds

@Entry("on_player_quit", "When the player quits the server", Colors.YELLOW, "fluent:person-subtract-20-filled")
/**
 * The `Player Quit Event` event is called when a player quits the server.
 *
 * ## How could this be used?
 *
 * This could be used to reset a boss when they leave or to teleport them outside a dungeon.
 */
class PlayerQuitEventEntry(
    override val id: String = "",
    override val name: String = "",
    override val triggers: List<Ref<TriggerableEntry>> = emptyList(),
) : EventEntry

@EntryListener(PlayerQuitEventEntry::class)
fun onQuit(event: PlayerQuitEvent, query: Query<PlayerQuitEventEntry>) {
    // Paper saves the player right after this event, so later changes to the player are lost.
    val finished = blockServerThread(QUIT_TRIGGER_TIMEOUT) {
        query.find().flatMap { it.eventTriggers }.toList().forceTriggerFor(event.player, context())
    }
    if (finished) return
    logger.warning(
        "The quit triggers of ${event.player.name} took longer than $QUIT_TRIGGER_TIMEOUT and will finish late. " +
                "Changes they make to the player may not be saved."
    )
}