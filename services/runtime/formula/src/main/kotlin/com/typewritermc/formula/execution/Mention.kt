package com.typewritermc.formula.execution

import com.typewritermc.authoring.Opened
import com.typewritermc.authoring.Position
import com.typewritermc.authoring.ValueReplacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.open
import com.typewritermc.authoring.remove
import com.typewritermc.authoring.root
import com.typewritermc.authoring.writeField
import com.typewritermc.identity.IdentityDefinition
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.mentionedAs
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

// A stored value can point to a party or a player. When that ends, the value loses it: a `Party?` becomes empty, a list loses
// the item and a map the row. Which part that is follows from the types, so it is found when the value is written. Reading
// it as empty later needs no types and no publication.

/** An identity that a stored row points to, and what of the row goes when it ends. */
data class Mention(
    /** What finds this when an identity ends, see [mentionedAs]. */
    val foundBy: Set<String>,
    /** The part that goes: the nearest one around the identity that the row can do without. */
    val at: ValuePath,
    /** Whether that part becomes null. Otherwise it is taken out, and the root takes the whole row. */
    val leavesNull: Boolean,
)

/** This row without each of its [mentions] that one of [ended] finds, or null when nothing is left of it. */
fun DataValue.without(
    mentions: List<Mention>,
    ended: Set<String>,
): DataValue? =
    mentions.filter { mention -> mention.foundBy.any(ended::contains) }.fold(this) { left, (_, at, leavesNull) ->
        if (at == ValuePath.root) return null
        val changed = if (leavesNull) left.writeField(at, DataValue.NULL) else left.remove(at)
        // A part that is not there any more went with one around it.
        (changed as? ValueReplacement.Replaced)?.value ?: left
    }

/** Finds what stored values of known types point to, and adds it to [found]. */
internal class MentionSearch(
    private val codec: StoredCodec,
    private val found: MutableList<Mention>,
) {
    /** Searches [value], the whole row, which is of [type]. */
    fun row(
        type: TypeUse,
        value: DataValue,
    ) = search(Position(type, value, ValueLocation(resource = NOWHERE, path = ValuePath.root)), Part(ValuePath.root))

    /** Searches [value], which the row of a thing keeps for its [field]. */
    fun field(
        field: ThingField,
        value: DataValue,
    ) {
        val at = ValuePath.root.field(field.id)
        search(Position(field.type, value, ValueLocation(resource = NOWHERE, path = at)), Part(at, field.type is TypeUse.NullableWrapper))
    }

    private class Part(
        val at: ValuePath,
        val leavesNull: Boolean = false,
    )

    /** [goes] is the nearest part around [position] that the row can do without. */
    private fun search(
        position: Position,
        goes: Part,
    ) {
        if (codec.catalog.isReadableAs(position.actual, IDENTITY)) {
            if (position.value is DataValue.NamedWrapper) {
                // The same identity is written in one way only, whatever type it was stored as here.
                val identity = codec.encode(codec.identity(position.value))
                found += Mention(identity.mentionedAs(), goes.at, goes.leavesNull)
            }
            return
        }
        when (val opened = codec.catalog.open(position)) {
            is Opened.Record -> {
                for (child in opened.children) {
                    search(child, if (child.declared is TypeUse.NullableWrapper) Part(child.at.path, leavesNull = true) else goes)
                }
            }

            is Opened.Items -> {
                opened.children.forEach { search(it, Part(it.at.path)) }
            }

            is Opened.Mapping -> {
                for (row in opened.rows) {
                    val whole = Part(position.at.path.item(row.id))
                    search(opened.key(row), whole)
                    search(opened.value(row), whole)
                }
            }

            else -> {}
        }
    }

    private companion object {
        val IDENTITY = IdentityDefinition.id.use()
        val NOWHERE = ResourceId(value = "")
    }
}
