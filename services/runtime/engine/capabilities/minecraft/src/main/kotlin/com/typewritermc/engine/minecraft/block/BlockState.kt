package com.typewritermc.engine.minecraft.block

import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.TypewriterType

/**
 * A block as it stands in a world: its [type] and what every one of its [properties] is set to, both as Minecraft writes
 * them, such as `lit` and `true`. Which properties a type has differs per release.
 */
@TypewriterType(id = BLOCK_STATE_TYPE_ID)
data class BlockState(
    val type: BlockType,
    val properties: Map<String, String> = emptyMap(),
)

/** Writing and reading the state of a block. */
@TypewriterFormulaProvider
object BlockStateFormulas {
    /** `blockState("furnace[facing=north,lit=true]")`: the state Minecraft writes this way, such as in `/setblock`. */
    fun blockState(written: String): BlockState {
        val parts = requireNotNull(STATE.matchEntire(written)) { "`$written` is not a block state. Write one such as `$EXAMPLE`." }
        val (type, listed) = parts.destructured
        val properties = if (listed.isEmpty()) emptyList() else listed.split(',').map { it.substringBefore('=') to it.substringAfter('=') }
        val names = properties.map { (name, _) -> name }
        require(names.size == names.distinct().size) { "`$written` sets a property twice." }
        return BlockState(BlockType.of(type), properties.toMap())
    }

    /** What the property [name] is set to, or null when this block has no such property. */
    fun BlockState.property(name: String): String? = properties[name]
}

private const val EXAMPLE = "minecraft:furnace[facing=north,lit=true]"
private const val PROPERTY = "[a-z0-9_]+=[a-z0-9_]+"
private val STATE = Regex("""([a-z0-9_.:/-]+)(?:\[((?:$PROPERTY(?:,$PROPERTY)*)?)])?""")

const val BLOCK_STATE_TYPE_ID = "0f499ebafadf447cb973cb8ae0917b02"
