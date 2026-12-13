package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.events.BlockBreak
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerJoin
import io.papermc.paper.event.player.AsyncChatEvent
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer
import org.bukkit.event.block.BlockBreakEvent
import org.bukkit.event.player.PlayerJoinEvent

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
        convert = { PlayerChat(player.protagonist, PlainTextComponentSerializer.plainText().serialize(message())) },
    )

/** Reports every block a player breaks; a denied break leaves the block. */
class BlockBreakSource(
    paper: PaperEvents,
) : Source<BlockBreak, Unit> by paper.source(
        BlockBreakEvent::class,
        BlockBreak::class,
        { player },
        convert = { BlockBreak(player.protagonist, block.type.key.asString()) },
    )
