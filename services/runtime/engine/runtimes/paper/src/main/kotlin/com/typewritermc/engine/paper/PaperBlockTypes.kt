package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.server.BlockReport
import com.typewritermc.engine.minecraft.server.ReportBlocks
import com.typewritermc.engine.minecraft.server.blockFacts
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Reporter
import kotlinx.coroutines.flow.Flow
import org.bukkit.Registry
import org.bukkit.plugin.Plugin

/** Reports the block types of this Paper with their properties, and again when a reload changed any of that. */
class PaperBlockTypes(
    private val paper: PaperEvents,
    private val plugin: Plugin,
) : Reporter<BlockReport> {
    override fun reports(engine: Engine): Flow<BlockReport> =
        paper.afterEachReload("block type") {
            val blocks =
                plugin.readEach(BLOCKS_A_TICK, { Registry.BLOCK }) { type ->
                    val states = type.createBlockDataStates().map { it.asString }
                    BlockType(type.key().asString()) to blockFacts(type.createBlockData().asString, states)
                }
            BlockReport(engine, blocks.sortedBy { (type, _) -> type.key }.toMap())
        }

    override fun write(
        report: BlockReport,
        run: String,
    ): GuardedWrite = ReportBlocks(report, run)

    private companion object {
        /** A block can have over a thousand states. */
        const val BLOCKS_A_TICK = 25
    }
}
