package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.server.ReportWorlds
import com.typewritermc.engine.minecraft.server.WorldEnvironment
import com.typewritermc.engine.minecraft.server.WorldFacts
import com.typewritermc.engine.minecraft.server.WorldReport
import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import org.bukkit.World.Environment
import org.bukkit.event.EventPriority
import org.bukkit.event.world.WorldLoadEvent
import org.bukkit.event.world.WorldUnloadEvent
import org.bukkit.plugin.Plugin
import org.bukkit.World as BukkitWorld

/** Reports the worlds this Paper has loaded, again after each one that loads or unloads. */
class PaperWorlds(
    private val paper: PaperEvents,
    private val plugin: Plugin,
) : Reporter<WorldReport> {
    override fun reports(engine: Engine): Flow<WorldReport> =
        flow {
            val changes = Channel<Unit>(Channel.CONFLATED)
            // Listening starts before the first read, so no change falls between them.
            val listeners =
                listOf(
                    paper.listen(WorldLoadEvent::class, EventPriority.MONITOR) { changes.trySend(Unit) },
                    paper.listen(WorldUnloadEvent::class, EventPriority.MONITOR) { changes.trySend(Unit) },
                )
            try {
                changes.trySend(Unit)
                // Paper still lists a world while it raises its unload. This read runs in a later task, when it is gone.
                for (change in changes) emit(plugin.onMainThread { WorldReport(engine, loaded()) })
            } finally {
                listeners.forEach(AutoCloseable::close)
            }
        }

    override fun write(
        report: WorldReport,
        run: String,
    ): GuardedWrite = ReportWorlds(report, run)

    private fun loaded(): Map<World, WorldFacts> = plugin.server.worlds.associate { World(it.key.asString()) to it.facts }
}

private val BukkitWorld.facts: WorldFacts
    get() =
        WorldFacts(
            minHeight = minHeight,
            maxHeight = maxHeight,
            environment =
                when (environment) {
                    Environment.NORMAL -> WorldEnvironment.Overworld
                    Environment.NETHER -> WorldEnvironment.Nether
                    Environment.THE_END -> WorldEnvironment.End
                    Environment.CUSTOM -> WorldEnvironment.Custom
                },
        )
