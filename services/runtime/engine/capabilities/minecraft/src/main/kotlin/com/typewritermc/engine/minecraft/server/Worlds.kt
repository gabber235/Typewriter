package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.engine.minecraft.space.WorldPoint
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.stored.Reported

/** The worlds each server has loaded. */
object Worlds : Reported<World, WorldReport, WorldFacts>(
    key = World::class,
    report = WorldReport::class,
    fact = WorldFacts::class,
    label = World.label,
    named = World::key,
    facts = WorldReport::worlds,
    written = { World.of(it) },
    describe = { "${it.environment}, from height ${it.minHeight} to ${it.maxHeight - 1}" },
)

/** A world must exist on a server, and a place in it must lie within the heights it has there. */
@TypewriterDynamicProvider
object WorldReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(Worlds)
        fits(WorldPoint::class, Worlds, { it.world }, WorldPoint::y) { point, facts -> heightProblem(point, facts) }
        fits(BlockLocation::class, Worlds, { it.world }, BlockLocation::y) { block, facts -> heightProblem(block, facts) }
    }
}

/** Someone stands on the highest block at the top itself, so a point can lie there. */
internal fun heightProblem(
    point: WorldPoint,
    facts: WorldFacts,
): String? =
    when {
        point.y < facts.minHeight -> below(point.world, facts)
        point.y > facts.maxHeight -> "This lies above `${point.world.key}`, which ends at height ${facts.maxHeight}."
        else -> null
    }

internal fun heightProblem(
    block: BlockLocation,
    facts: WorldFacts,
): String? =
    when {
        block.y < facts.minHeight -> below(block.world, facts)
        block.y >= facts.maxHeight -> "This block lies above `${block.world.key}`, whose highest is at ${facts.maxHeight - 1}."
        else -> null
    }

private fun below(
    world: World,
    facts: WorldFacts,
) = "This lies below `${world.key}`, whose lowest block is at ${facts.minHeight}."
