package com.typewritermc.playtest.plugin

import org.bukkit.entity.Player

/**
 * The vanilla and Paper state of a player, which Paper wipes before every attempt so each attempt finds
 * its players as players who never played: every [kind][PaperState] Paper itself keeps, then the
 * inventory. State a plugin keeps is that plugin's to reset on the [PlayerWipeEvent]. Main thread only.
 */
internal class Wipe {
    /** Clears every kind Paper keeps, then the inventory, as closing a container can return items to it. */
    fun wipe(player: Player) {
        for (state in PaperState.entries) state.wipe(player)
        player.inventory.clear()
        player.setItemOnCursor(null)
    }
}
