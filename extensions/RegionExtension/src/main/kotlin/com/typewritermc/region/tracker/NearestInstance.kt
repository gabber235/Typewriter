package com.typewritermc.region.tracker

import com.typewritermc.core.utils.point.Position
import com.typewritermc.region.RegionEngine
import com.typewritermc.region.data.DistanceMode
import com.typewritermc.region.data.RegionData
import org.bukkit.entity.Player

/**
 * The tracker whose boundary is closest to [position] and the signed distance to it, or `null`
 * when no tracker can measure the position. Inside distances are negative, so the instance the
 * position is deepest in wins over one it is merely near.
 */
fun List<RegionTracker>.nearestTo(position: Position, mode: DistanceMode): Pair<RegionTracker, Double>? =
    mapNotNull { tracker -> tracker.signedDistance(position, mode)?.let { tracker to it } }
        .minByOrNull { (_, distance) -> distance }

internal fun insideAnyInstance(engine: RegionEngine, data: RegionData, player: Player): Boolean =
    engine.instances(data, player).any { it.isInside(player) }
