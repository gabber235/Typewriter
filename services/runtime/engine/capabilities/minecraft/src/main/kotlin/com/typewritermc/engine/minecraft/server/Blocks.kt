package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.block.BlockState
import com.typewritermc.engine.minecraft.block.BlockStateFormulas.blockState
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.TypewriterDynamicProvider
import com.typewritermc.stored.Reported
import com.typewritermc.stored.ReportedChoices

/** The block types each server has. */
object Blocks : Reported<BlockType, BlockReport, BlockFacts>(
    key = BlockType::class,
    report = BlockReport::class,
    fact = BlockFacts::class,
    label = BlockType.label,
    named = BlockType::key,
    facts = BlockReport::blocks,
    written = { BlockType.of(it) },
    describe = ::optionsText,
)

/** The states of the blocks each server has. A creator picks a block first and adds one property after the other. */
object BlockStates : ReportedChoices<BlockState, BlockType, BlockFacts>(
    type = BlockState::class,
    reported = Blocks,
    key = BlockState::type,
    plain = { BlockState(it) },
    named = ::stateText,
    written = { blockState(it) },
    continued = ::statesFrom,
    describe = { state, facts -> optionsText(facts).takeIf { state.properties.isEmpty() } },
)

/** A block type must exist on a server, and a state must only set what its type can be set to there. */
@TypewriterDynamicProvider
object BlockReports : DynamicProvider {
    override fun Dynamics.register() {
        reported(Blocks)
        choices(BlockStates)
        fits(BlockState::class, Blocks, { it.type }, BlockState::properties) { state, facts -> propertyProblem(state, facts) }
    }
}

/** Every property of a block with all it can be set to, such as `lit: true, false (default)`. */
internal fun optionsText(facts: BlockFacts): String =
    facts.properties.entries
        .joinToString("; ") { (name, property) ->
            "$name: ${property.values.joinToString { if (it == property.default) "$it (default)" else it }}"
        }.ifEmpty { "no properties" }

/** [state] as Minecraft writes it, with its properties in the order of their names. */
internal fun stateText(state: BlockState): String =
    state.type.key +
        state.properties.entries
            .sortedBy { it.key }
            .joinToString(",", "[", "]") { (name, value) -> "$name=$value" }
            .takeIf { state.properties.isNotEmpty() }
            .orEmpty()

/**
 * The states that the [text] of a state such as `furnace[facing=north,li` can go on to by setting one more property to
 * anything a server lets it be. The state written so far comes first, unless a property is only half written. A text that
 * names no block with properties leads nowhere.
 */
internal fun statesFrom(
    text: String,
    facts: (BlockType) -> List<BlockFacts>,
): List<BlockState> {
    val type =
        try {
            BlockType.of(text.substringBefore('['))
        } catch (_: IllegalArgumentException) {
            return emptyList()
        }
    val options = mutableMapOf<String, Set<String>>()
    facts(type).forEach { on -> on.properties.forEach { (name, property) -> options[name] = options[name].orEmpty() + property.values } }
    val listed = text.substringAfter('[', "")
    val parts = listed.removeSuffix("]").split(',')
    val open = if (listed.endsWith("]")) "" else parts.last()
    val done = (if (listed.endsWith("]")) parts else parts.dropLast(1)).filter { it.isNotEmpty() }
    val set = done.associate { it.substringBefore('=') to it.substringAfter('=', "") }
    if (options.isEmpty() || set.size != done.size || set.values.any { it.isEmpty() }) return emptyList()
    val next =
        options.filterKeys { it !in set }.flatMap { (name, values) ->
            values.filter { "$name=$it".startsWith(open) }.map { BlockState(type, set + (name to it)) }
        }
    return if (open.isEmpty()) listOf(BlockState(type, set)) + next else next
}

/** The first thing [state] sets that its block cannot have, or null when all of it fits. */
internal fun propertyProblem(
    state: BlockState,
    facts: BlockFacts,
): String? =
    state.properties.entries.firstNotNullOfOrNull { (name, value) ->
        val property = facts.properties[name]
        when {
            property == null -> "`${state.type.key}` has no property `$name`."
            value !in property.values -> "`$name` of `${state.type.key}` cannot be `$value`, only ${property.values.joinToString()}."
            else -> null
        }
    }
