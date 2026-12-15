package com.typewritermc.region.entries.event

import com.typewritermc.core.interaction.InteractionContext
import com.typewritermc.core.interaction.context
import com.typewritermc.core.interaction.withContext
import com.typewritermc.engine.paper.entry.entries.CancelableEventEntry
import com.typewritermc.engine.paper.entry.entries.Var
import com.typewritermc.engine.paper.entry.entries.shouldCancel
import com.typewritermc.engine.paper.entry.triggerAllFor
import com.typewritermc.engine.paper.utils.toPosition
import com.typewritermc.region.data.CrossingCause
import com.typewritermc.region.data.RegionData
import org.bukkit.entity.Player

/**
 * Base interface for the region event entries. Each carries a [region], a [causes] filter
 * limiting which crossing kinds fire, and a [boundaryInset] hysteresis.
 *
 * Concrete entries also extend [CancelableEventEntry] so users can halt the underlying
 * Bukkit event when the crossing is player driven.
 */
interface RegionEventEntry : CancelableEventEntry {
    val region: RegionData

    /**
     * The crossing causes this entry reacts to. An empty list reacts to any cause. To
     * split behavior across causes, use two entries with different cause filters on the
     * same region.
     */
    val causes: List<CrossingCause>

    /**
     * Hysteresis distance in blocks. The enter fires the moment the boundary is crossed;
     * a member must then move more than this distance clear of the region before the
     * leave fires. This prevents repeat fires from a player walking along the boundary
     * without ever delaying the enter. A value of `0.0` fires the leave on the exact
     * boundary.
     *
     * The inset belongs to the entry rather than the region, so two entries on the same
     * region can use different values.
     */
    val boundaryInset: Var<Double>
}

/**
 * An empty cause list matches any cause.
 */
internal fun List<CrossingCause>.matches(cause: CrossingCause): Boolean =
    isEmpty() || contains(cause)

/**
 * The context a crossing triggers with. A [carrier] adds its current position and name, so
 * the position is read when the crossing fires and follows the carrier.
 */
internal fun RegionEventEntry.crossingContext(carrier: Player?): InteractionContext {
    if (carrier == null) return context()
    return withContext {
        RegionEventContextKeys.CARRIER_POSITION += carrier.location.toPosition()
        RegionEventContextKeys.CARRIER_NAME += carrier.name
    }
}

/**
 * Triggers this entry's pipeline for [player] when [cause] is one of its causes, and reports
 * whether the underlying Bukkit event should cancel. [carrier] is the player carrying the
 * region, or `null` for a region nobody carries.
 */
internal fun RegionEventEntry.dispatch(player: Player, cause: CrossingCause, carrier: Player?): Boolean {
    if (!causes.matches(cause)) return false
    val entries = listOf(this)
    entries.triggerAllFor(player, crossingContext(carrier))
    return entries.shouldCancel(player)
}
