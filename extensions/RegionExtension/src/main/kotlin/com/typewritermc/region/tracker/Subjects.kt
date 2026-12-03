package com.typewritermc.region.tracker

import com.typewritermc.region.data.RegionDefinition
import com.typewritermc.region.data.isCarried
import org.bukkit.entity.Player

/**
 * Which players a [RegionTracker] classifies, relative to the player that placed it.
 */
enum class Subjects {
    /** Every player. A shared tracker, or a carried one that includes its carrier. */
    EVERYONE,

    /** Only the viewer. A tracker whose placement depends on the viewer. */
    ONLY_VIEWER,

    /** Every player except the viewer. A carried region that leaves its carrier out. */
    EVERYONE_BUT_VIEWER;

    companion object {
        fun of(definition: RegionDefinition, viewer: Player?): Subjects = when {
            viewer == null -> EVERYONE
            !definition.isCarried -> ONLY_VIEWER
            definition.includeCarrier -> EVERYONE
            else -> EVERYONE_BUT_VIEWER
        }
    }
}
