package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.space.World
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

/** The worlds [engine] has loaded, each with what holds for it on that server. */
@TypewriterType(id = WORLD_REPORT_TYPE_ID)
data class WorldReport(
    @Key override val engine: Engine,
    val worlds: Map<World, WorldFacts>,
) : ServerReport

/** One world as one server has it. Its lowest block is at [minHeight], and its highest is one below [maxHeight]. */
@TypewriterType(id = WORLD_FACTS_TYPE_ID)
data class WorldFacts(
    val minHeight: Int,
    val maxHeight: Int,
    val environment: WorldEnvironment,
) {
    init {
        require(minHeight < maxHeight) { "A world has at least one layer of blocks." }
    }
}

/** What kind of dimension a world is. [Custom] is one a data pack or plugin made. */
@TypewriterType(id = WORLD_ENVIRONMENT_TYPE_ID)
enum class WorldEnvironment { Overworld, Nether, End, Custom }

@Transaction
context(tx: GuardedTransaction)
fun reportWorlds(
    report: WorldReport,
    run: String,
) {
    tx.replace(worldReport(report.engine), report, run)
}

const val WORLD_REPORT_TYPE_ID = "6453b910539d495cafd3957cff02138a"
const val WORLD_FACTS_TYPE_ID = "a8497b7032224e678992f91b8cf359aa"
const val WORLD_ENVIRONMENT_TYPE_ID = "bd7c51b4325441d2b5be7f14b75cadf0"
