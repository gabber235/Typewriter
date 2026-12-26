package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.server.GameReport
import com.typewritermc.engine.minecraft.server.ReportGame
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf
import org.bukkit.plugin.Plugin

/** Reports once which Minecraft this Paper runs, which only another start changes. */
class PaperGame(
    private val plugin: Plugin,
) : Reporter<GameReport> {
    override fun reports(engine: Engine): Flow<GameReport> = flowOf(GameReport(engine, releaseOf(plugin.server.minecraftVersion)))

    override fun write(
        report: GameReport,
        run: String,
    ): GuardedWrite = ReportGame(report, run)
}

/** The release [written] names, or null for a snapshot or a release candidate. */
internal fun releaseOf(written: String): GameVersion? {
    try {
        return GameVersion.parse(written)
    } catch (_: IllegalArgumentException) {
        return null
    }
}
