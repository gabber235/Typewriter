package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperEventPolicy
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.engine.views.FollowAccepted
import com.typewritermc.engine.views.FollowRevoked
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.events.acceptedFollow
import com.typewritermc.extensions.basic.events.stopsFollow
import io.papermc.paper.event.player.AsyncChatEvent
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer
import org.bukkit.event.EventPriority

// A player's answers to the panel, typed in chat. A panel that asks or follows observes them, so they are taken from chat
// only meanwhile, before the message becomes a public one or a PlayerChat.

class FollowAcceptedSource(
    paper: PaperEvents,
) : Source<FollowAccepted, Unit> by paper.playerSource(
        AsyncChatEvent::class,
        FollowAccepted::class,
        causedBy = { player },
        policy = PaperEventPolicy(priority = EventPriority.LOWEST),
        apply = { isCancelled = true },
        convert = { acceptedFollow(text)?.let { FollowAccepted(player.protagonist, it) } },
    )

class FollowRevokedSource(
    paper: PaperEvents,
) : Source<FollowRevoked, Unit> by paper.playerSource(
        AsyncChatEvent::class,
        FollowRevoked::class,
        causedBy = { player },
        policy = PaperEventPolicy(priority = EventPriority.LOWEST),
        apply = { isCancelled = true },
        convert = { if (stopsFollow(text)) FollowRevoked(player.protagonist) else null },
    )

private val AsyncChatEvent.text: String get() = PlainTextComponentSerializer.plainText().serialize(message())
