package com.typewritermc.engine.paper

import org.bukkit.entity.Player
import org.bukkit.event.Event
import org.bukkit.event.player.PlayerInteractEvent
import org.bukkit.inventory.EquipmentSlot
import java.util.Collections
import java.util.WeakHashMap

/**
 * Tells one click of a player from the next. The game tries a right click with the main hand first and, when that did
 * nothing, again with the off hand, and Paper raises an event for each try. A player's events arrive in the order of their
 * tries, so this needs no clock. Main thread only.
 */
class PaperClicks {
    /** The players whose latest main hand try was denied. */
    private val denied: MutableSet<Player> = Collections.newSetFromMap(WeakHashMap())

    /**
     * Whether [event] starts a click. The off hand's try of a click that already started does not, and is cancelled here
     * when that click was [denied]. In the air the game skips an empty main hand, so there the off hand can start one.
     */
    fun starts(
        event: PlayerInteractEvent,
        mainHandEmpty: Boolean,
    ): Boolean {
        val again = event.hand == EquipmentSlot.OFF_HAND && (event.clickedBlock != null || !mainHandEmpty)
        if (again) {
            if (event.player in denied) event.isCancelled = true
            return false
        }
        // Stepping on a block has no hand and can happen between two tries.
        if (event.hand != null) denied -= event.player
        return true
    }

    /** The click [event] started was denied, so its off hand try must not happen either. */
    fun denied(event: PlayerInteractEvent) {
        if (event.hand != null) denied += event.player
    }
}

/**
 * Whether a plugin cancelled all of this click. Paper calls every click in the air cancelled, since it has no block to
 * use, so only the item tells there.
 */
val PlayerInteractEvent.isFullyCancelled: Boolean
    get() = useInteractedBlock() == Event.Result.DENY && useItemInHand() == Event.Result.DENY
