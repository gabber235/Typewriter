package com.typewritermc.testing.routes

import com.typewritermc.capability.RealmCapabilities
import com.typewritermc.capability.RealmCapability
import com.typewritermc.capability.RealmComputationContext
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

/** The skills a server has, with the highest level of each. */
@TypewriterType(id = "a0000000000000000000000000000967")
data class FixtureSkills(
    @Key override val engine: Engine,
    val skills: Map<String, Int>,
) : ServerReport

@Transaction
context(tx: GuardedTransaction)
fun reportFixtureSkills(
    report: FixtureSkills,
    run: String,
) {
    tx.replace(fixtureSkills(report.engine), report, run)
}

/** An ore a server can have or lack, named by its [key]. */
@JvmInline
@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e01")
value class FixtureOre(
    val key: String,
)

/** What a server says of an ore: how deep it lies there. */
@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e02")
data class FixtureOreFacts(
    val deepest: Int,
)

/** The ores a server has, or null when it cannot tell. */
@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e03")
data class FixtureOres(
    @Key override val engine: Engine,
    val ores: Map<FixtureOre, FixtureOreFacts>?,
) : ServerReport

/** Ore to dig up at [depth], which holds only the key of the ore. */
@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e04")
data class FixtureVein(
    val ore: FixtureOre,
    val depth: Int,
)

private fun oreWritten(text: String): FixtureOre {
    require(text.all { it in 'a'..'z' }) { "An ore has only small letters." }
    return FixtureOre(text)
}

object FixtureReportedOres : Reported<FixtureOre, FixtureOres, FixtureOreFacts>(
    key = FixtureOre::class,
    report = FixtureOres::class,
    fact = FixtureOreFacts::class,
    label = "ore",
    named = FixtureOre::key,
    facts = FixtureOres::ores,
    written = ::oreWritten,
    describe = { "at most ${it.deepest} deep" },
)

private fun veinWritten(text: String): FixtureVein =
    FixtureVein(oreWritten(text.substringBefore('@')), text.substringAfter('@', "0").toInt())

/** Veins a creator picks by their ore, written such as `coal@30`. An `@` leads to the deepest vein of each server. */
object FixtureVeins : ReportedChoices<FixtureVein, FixtureOre, FixtureOreFacts>(
    type = FixtureVein::class,
    reported = FixtureReportedOres,
    key = FixtureVein::ore,
    plain = { FixtureVein(it, 0) },
    named = { if (it.depth == 0) it.ore.key else "${it.ore.key}@${it.depth}" },
    written = ::veinWritten,
    continued = { text, facts ->
        if (text.endsWith('@')) {
            val ore = oreWritten(text.removeSuffix("@"))
            facts(ore).map { FixtureVein(ore, it.deepest) }.distinct()
        } else {
            emptyList()
        }
    },
)

/** The game a server runs, whose [release] counts up, or null when it cannot tell. */
@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e05")
data class FixtureGame(
    @Key override val engine: Engine,
    val release: Int?,
) : ServerReport

@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e06")
data class FixtureGameFacts(
    val release: Int,
    val edition: FixtureEdition,
)

/** What a release goes by, such as `2.1`, which formulas can write out and read back from its own text. */
@TypewriterType(id = "3c1d9a5e7f204b8c9d6e5a4b3c2f1e07")
data class FixtureEdition(
    val first: Int,
    val second: Int,
) {
    override fun toString(): String = "$first.$second"
}

private fun editionWritten(text: String): FixtureEdition {
    val numbers = text.split('.').mapNotNull { it.toIntOrNull() }
    require(numbers.size == 2) { "Write an edition such as `2.1`." }
    return FixtureEdition(numbers[0], numbers[1])
}

/** What a server says of itself. */
object FixtureGames : Reported<Engine, FixtureGame, FixtureGameFacts>(
    key = Engine::class,
    report = FixtureGame::class,
    fact = FixtureGameFacts::class,
    label = "server",
    named = { it.id.value },
    facts = { report -> report.release?.let { mapOf(report.engine to FixtureGameFacts(it, FixtureEdition(it, 1))) } },
)

/** From this depth on a vein needs the second release. */
private const val DEEP = 100

/** An ore must exist on a server, and a vein must not lie deeper than its ore does there. The deepest one only warns. */
@TypewriterDynamicProvider
object FixtureOreReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(FixtureReportedOres)
        choices(FixtureVeins)
        reported(FixtureGames)
        fitsServer(FixtureVein::class, FixtureGames, FixtureVein::depth) { vein, game ->
            "A vein this deep needs release 2.".takeIf { vein.depth >= DEEP && game.release < 2 }
        }
        literals("fixture", "ore", FixtureOre::class, ::oreWritten)
        literals("fixture", "edition", FixtureEdition::class, ::editionWritten)
        fits(FixtureVein::class, FixtureReportedOres, FixtureVein::ore, FixtureVein::depth) { vein, facts ->
            "`${vein.ore.key}` lies at most ${facts.deepest} deep.".takeIf { vein.depth > facts.deepest }
        }
        warns(FixtureVein::class, FixtureReportedOres, FixtureVein::ore, FixtureVein::depth) { vein, facts ->
            "No `${vein.ore.key}` lies below this vein.".takeIf { vein.depth == facts.deepest }
        }
    }
}

/** A computation that tells apart what each server said of an ore. */
@RealmCapabilities
class FixtureOreCapabilities {
    /** How deep [ore] lies on each server that has it, or that none of them is known yet. */
    @RealmCapability.Computation
    context(context: RealmComputationContext)
    suspend fun oreDepths(ore: FixtureOre): FixtureMessage {
        val servers = context.serversOn(FixtureReportedOres, ore) ?: return FixtureMessage("unread")
        return FixtureMessage(servers.joinToString { "${it.server} ${it.fact?.deepest}" })
    }
}

@TypewriterFormulaProvider
object FixtureOreFormulas {
    /** `fixtureOre("coal")`: the ore with this key. */
    fun fixtureOre(key: String): FixtureOre = FixtureOre(key)
}

@Transaction
context(tx: GuardedTransaction)
fun reportFixtureOres(
    report: FixtureOres,
    run: String,
) {
    tx.replace(fixtureOres(report.engine), report, run)
}

@Transaction
context(tx: GuardedTransaction)
fun reportFixtureGame(
    report: FixtureGame,
    run: String,
) {
    tx.replace(fixtureGame(report.engine), report, run)
}
