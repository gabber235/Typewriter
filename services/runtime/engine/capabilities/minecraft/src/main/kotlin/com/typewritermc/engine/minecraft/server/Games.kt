package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Item
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.identity.Engine
import com.typewritermc.stored.Reported

/** The Minecraft each server runs. A server on a snapshot cannot tell which release it counts as. */
object Games : Reported<Engine, GameReport, GameFacts>(
    key = Engine::class,
    report = GameReport::class,
    fact = GameFacts::class,
    label = "server",
    named = { it.id.value },
    facts = { report -> report.version?.let { mapOf(report.engine to GameFacts(it)) } },
    describe = { "Minecraft ${it.gameVersion}" },
)

/** An item must hold only what the release of a server can keep. */
@TypewriterDynamicProvider
object GameReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(Games)
        literals("minecraft", "version", GameVersion::class) { GameVersion.parse(it) }
        fitsServer(Item::class, Games) { item, facts -> versionProblem(item, facts.gameVersion) }
    }
}

/** Compares releases by their numbers, as in ``engine.gameVersion >= minecraft.version.`1.21.5` ``. */
@TypewriterFormulaProvider
object GameVersionFormulas {
    /** Whether this release comes before, with or after [other]: below, at or above zero. */
    @TypewriterFormulaName("compareTo")
    fun GameVersion.compare(other: GameVersion): Int = compareTo(other)
}

/** What a server on [version] could not keep of [item], each part with where it is, or null when it keeps everything. */
internal fun versionProblem(
    item: Item,
    version: GameVersion,
): String? =
    item
        .mismatches(version)
        .takeIf { it.isNotEmpty() }
        ?.joinToString("; ") { (it.path + it.reason).joinToString(": ") }
