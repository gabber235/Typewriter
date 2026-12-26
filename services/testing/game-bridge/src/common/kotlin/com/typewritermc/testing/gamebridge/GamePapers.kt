package com.typewritermc.testing.gamebridge

import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.Known
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

// All an extension needs to let servers say which values of a plugin they have. The types, the write and what they mean
// to a creator are here, where every engine and the realm load them. Only [ReportsGamePaper] needs the plugin.

/** A Paper of the game pool, by the [name] the pool started it under. */
@JvmInline
@TypewriterType(id = "544f4374256740a59c36a9b86c677dcd")
value class GamePaper(
    val name: String,
)

/** The Papers of the pool that [engine] runs on, which is the one the Playtest plugin there belongs to. */
@TypewriterType(id = "6a8419fc3dc04686a5ddb6bdae4e6884")
data class GamePaperReport(
    @Key override val engine: Engine,
    val papers: Set<GamePaper>,
) : ServerReport

@Transaction
context(tx: GuardedTransaction)
fun reportGamePapers(
    report: GamePaperReport,
    run: String,
) {
    tx.replace(gamePaperReport(report.engine), report, run)
}

object GamePapers : Reported<GamePaper, GamePaperReport, Known>(
    key = GamePaper::class,
    report = GamePaperReport::class,
    fact = Known::class,
    label = "game Paper",
    named = GamePaper::name,
    facts = { report -> report.papers.associateWith { Known } },
)

@TypewriterDynamicProvider
object GamePaperReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(GamePapers)
    }
}
