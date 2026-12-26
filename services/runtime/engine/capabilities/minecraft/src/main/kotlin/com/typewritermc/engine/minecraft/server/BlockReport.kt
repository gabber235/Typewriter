package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.block.BlockStateFormulas.blockState
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

/** The block types [engine] has, each with the properties it has on that server. */
@TypewriterType(id = BLOCK_REPORT_TYPE_ID)
data class BlockReport(
    @Key override val engine: Engine,
    val blocks: Map<BlockType, BlockFacts>,
) : ServerReport

/** The [properties] of one block type by name, such as `facing`. */
@TypewriterType(id = BLOCK_FACTS_TYPE_ID)
data class BlockFacts(
    val properties: Map<String, BlockProperty>,
)

/** One property of a block: every value it can be set to, in the order of the game, and what it is unless something sets it. */
@TypewriterType(id = BLOCK_PROPERTY_TYPE_ID)
data class BlockProperty(
    val values: List<String>,
    val default: String,
) {
    init {
        require(default in values) { "The default `$default` is none of the values of its property." }
    }
}

/** What the [states] of one block type say about it, each written as Minecraft does, with the [default] one among them. */
fun blockFacts(
    default: String,
    states: Iterable<String>,
): BlockFacts {
    val all = states.map { blockState(it).properties }
    return BlockFacts(
        blockState(default).properties.entries.sortedBy { it.key }.associate { (name, value) ->
            name to BlockProperty(all.mapNotNull { it[name] }.distinct(), value)
        },
    )
}

@Transaction
context(tx: GuardedTransaction)
fun reportBlocks(
    report: BlockReport,
    run: String,
) {
    tx.replace(blockReport(report.engine), report, run)
}

const val BLOCK_REPORT_TYPE_ID = "ba599ee94bda419a97f6f489fea7ee55"
const val BLOCK_FACTS_TYPE_ID = "e56cbc615b4b428e861c5b109aca6fb8"
const val BLOCK_PROPERTY_TYPE_ID = "08d3bda10567464485cc295cc57e98fe"
