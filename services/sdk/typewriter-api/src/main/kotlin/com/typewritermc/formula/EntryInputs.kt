package com.typewritermc.formula

import com.typewritermc.events.InteractionContext
import com.typewritermc.types.Type
import com.typewritermc.types.TypewriterType

/**
 * A value an entry asks of every link into it. The formulas of the entry and of all behind it read it by its [name]. The
 * [type] says whether it is needed: only one that can be null may stay empty. Links and formulas remember an input by its
 * place in the list, so a creator can rename it.
 */
@TypewriterType(id = "c00e8cbbf29a47a6b271d281a2ea8249")
data class EntryInput(
    val name: String,
    val type: Type,
)

/** The field of a link that says when a chain goes along it. What the link fills in is worked out only then. */
const val LINK_CONDITION = "condition"

/** What a link fills in for one input of the entry it leads to. [input] is the id of that input in the list of the entry. */
@TypewriterType(id = "f95390b1563c4aebb36f02f3460ade41")
abstract class FilledInput {
    abstract val input: String
}

/** A [value] of [T], worked out when the chain goes on, from what the entry before the link knows by then. */
@TypewriterType(id = "8c0f3c2577774928835394a385d945b5")
data class InputValue<T>(
    override val input: String,
    val value: Var<T, InteractionContext>,
) : FilledInput()
