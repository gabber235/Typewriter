package com.typewritermc.playtest.bridge

import com.typewritermc.engine.events.Chains
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.events.EnginePart
import com.typewritermc.playtest.plugin.PlayerWipeEvent

/**
 * Drops the parked chains of a player Paper wipes for a new attempt, so no chain of one attempt reaches the next. The
 * listener lives as long as the deployment's [PaperEvents].
 */
class WipeDropsChains(
    events: PaperEvents,
    chains: Chains,
) : EnginePart {
    init {
        events.listen(PlayerWipeEvent::class, ignoreCancelled = false) { wiped ->
            chains.wipe(wiped.player.protagonist)
        }
    }
}
