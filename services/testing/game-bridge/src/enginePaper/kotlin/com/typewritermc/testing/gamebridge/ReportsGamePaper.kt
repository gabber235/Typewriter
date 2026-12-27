package com.typewritermc.testing.gamebridge

import com.typewritermc.identity.Engine
import com.typewritermc.playtest.plugin.PlaytestPlugin
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import org.bukkit.plugin.java.JavaPlugin

/**
 * Reports what the Playtest plugin knows. This source part loads only on a server with that plugin, so any other server
 * never reports, and a creator hears that it is unknown there instead of absent.
 */
class ReportsGamePaper : Reporter<GamePaperReport> {
    override fun reports(engine: Engine): Flow<GamePaperReport> =
        flow { emit(GamePaperReport(engine, setOf(GamePaper(JavaPlugin.getPlugin(PlaytestPlugin::class.java).paper)))) }

    override fun write(
        report: GamePaperReport,
        run: String,
    ): GuardedWrite = ReportGamePapers(report, run)
}
