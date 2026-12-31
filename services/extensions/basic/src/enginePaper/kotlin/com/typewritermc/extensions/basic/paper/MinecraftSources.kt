package com.typewritermc.extensions.basic.paper

import com.destroystokyo.paper.event.server.ServerTickStartEvent
import com.typewritermc.elements.Entry
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.events.EventKey
import com.typewritermc.events.Serving
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerJoin
import com.typewritermc.extensions.basic.events.Tick
import com.typewritermc.extensions.basic.events.TickSchedule
import com.typewritermc.extensions.basic.events.TickSubscription
import com.typewritermc.identity.ResourceIdentity
import io.papermc.paper.event.player.AsyncChatEvent
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer
import org.bukkit.event.player.PlayerJoinEvent
import kotlin.reflect.KClass

/** Reports every join on this Paper; the engine holds the player's session first, so the join is decided here. */
class PlayerJoinSource(
    paper: PaperEvents,
) : Source<PlayerJoin, Unit> by paper.playerSource(PlayerJoinEvent::class, PlayerJoin::class, convert = { PlayerJoin(player.protagonist) })

/** Reports every chat message as plain text; a denied message is not sent. Paper raises chat off the main thread. */
class PlayerChatSource(
    paper: PaperEvents,
) : Source<PlayerChat, Unit> by paper.playerSource(
        AsyncChatEvent::class,
        PlayerChat::class,
        causedBy = { player },
        convert = { PlayerChat(player.protagonist, PlainTextComponentSerializer.plainText().serialize(message())) },
    )

/**
 * Emits a [Tick] for each served subscription at the start of every server tick its [TickSchedule] finds it due: one
 * whole interval after the tick its key opened, then every interval. A chain a tick starts runs at the end of the same
 * tick.
 */
class TickSource(
    private val paper: PaperEvents,
) : Source<Tick<*>, TickSubscription> {
    @Suppress("UNCHECKED_CAST")
    override val event: KClass<Tick<*>> = Tick::class as KClass<Tick<*>>
    override val subscription: KClass<TickSubscription> = TickSubscription::class

    /** A tick says only that time passed, so a live value read between two ticks need not wait for the next. */
    override fun first(
        subscription: TickSubscription,
        resource: ResourceIdentity<Entry>?,
    ): Tick<*> = Tick(subscription, resource)

    override fun open(sink: Sink<Tick<*>>): Serving<TickSubscription> {
        val schedule = TickSchedule()
        val listening =
            paper.listen(ServerTickStartEvent::class, ignoreCancelled = false) { tick ->
                schedule.started(tick.tickNumber.toLong()).forEach { sink.decide(it, null) }
            }
        return object : Serving<TickSubscription> {
            override fun changed(
                toServe: Map<EventKey, TickSubscription>,
                closed: Set<EventKey>,
            ) = schedule.changed(toServe, closed)

            override fun close() = listening.close()
        }
    }
}
