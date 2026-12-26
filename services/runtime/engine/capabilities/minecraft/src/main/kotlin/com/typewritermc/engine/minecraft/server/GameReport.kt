package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

/** The Minecraft [engine] runs. [version] is null on a snapshot, which has no place in the order of releases. */
@TypewriterType(id = GAME_REPORT_TYPE_ID)
data class GameReport(
    @Key override val engine: Engine,
    val version: GameVersion?,
) : ServerReport

/** What a server says of itself, which a formula reads as `engine.gameVersion`. */
@TypewriterType(id = GAME_FACTS_TYPE_ID)
data class GameFacts(
    val gameVersion: GameVersion,
)

@Transaction
context(tx: GuardedTransaction)
fun reportGame(
    report: GameReport,
    run: String,
) {
    tx.replace(gameReport(report.engine), report, run)
}

const val GAME_REPORT_TYPE_ID = "8cf2fe299a58f522e10d401a8985c372"
const val GAME_FACTS_TYPE_ID = "715dff97c78d4c03dc5a2106d5356e07"
