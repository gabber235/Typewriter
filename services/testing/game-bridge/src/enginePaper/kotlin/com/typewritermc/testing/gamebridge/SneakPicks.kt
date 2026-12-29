package com.typewritermc.testing.gamebridge

import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.engine.views.ResourcePicked
import com.typewritermc.events.Source
import com.typewritermc.types.ResourceId
import org.bukkit.event.player.PlayerToggleSneakEvent

/**
 * Stands in for a game tool that lets a player select content: a player who starts to sneak picks the resource named
 * after them. It runs only while a panel pane follows that player.
 */
class SneakPicks(
    paper: PaperEvents,
) : Source<ResourcePicked, Unit> by paper.playerSource(
        PlayerToggleSneakEvent::class,
        ResourcePicked::class,
        causedBy = { player },
        convert = { if (isSneaking) ResourcePicked(player.protagonist, ResourceId("picked-by-${player.uniqueId}")) else null },
    )
