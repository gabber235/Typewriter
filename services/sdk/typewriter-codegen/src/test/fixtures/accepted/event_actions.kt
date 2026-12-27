@file:JvmName("EventActions")

package fixture

import com.typewritermc.authoring.BoundPath
import com.typewritermc.discovery.Authoring
import com.typewritermc.events.Event
import com.typewritermc.expression.field
import com.typewritermc.expression.literal
import com.typewritermc.identity.Protagonist
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.emit
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000976")
data class SayTo(
    val player: Protagonist,
    val text: String,
) : Event

// An event without fields still has a typed action.
@TypewriterType(id = "a0000000000000000000000000000972")
data object Rang : Event

@TypewriterType(id = "a0000000000000000000000000000973")
data class Letter(
    val body: String,
) : Resource

// An event that asks a server for a value names the field it is for.
@TypewriterType(id = "a0000000000000000000000000000f1d")
data class NameAsked(
    val player: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<String>,
) : Event

@TypewriterType(id = "a0000000000000000000000000000f1e")
data class Stamp(
    val price: Int,
)

@TypewriterType(id = "a0000000000000000000000000000f1f")
data class StampAsked(
    val player: Protagonist,
    @kotlinx.serialization.Contextual val into: BoundPath<Stamp>,
) : Event

object LetterEditor : Authoring {
    // A presentation of a value that is no resource can have the whole value filled, wherever a field holds one.
    val stamp = StampDefinition.presentation {
        button(
            label = literal("Use a stamp"),
            action = emit(StampAskedAction(player = context.read(EditorContext.targetProtagonist), into = boundPath())),
        )
        remainingFields()
    }

    val inspector = LetterDefinition.presentation {
        // The chosen player and the field may both be missing: the panel disables the button until they are present.
        button(
            label = literal("Say it"),
            action = emit(SayToAction(player = context.read(EditorContext.targetProtagonist), text = expressions.body)),
        )
        button(label = literal("Ring"), action = emit(RangAction()))
    }
}

fun main(args: Array<String>) {
    val action = SayToAction(player = literal("a letter").field("sender"), text = literal("hello"))
    check(action.event == SayToDefinition.id) { "the action names its event" }
    check(action.fields.map { it.name } == listOf("player", "text")) { "every field of the event, in order" }
    val filling = NameAskedAction(player = literal("a letter").field("sender"), into = literal("a letter").field("body"))
    check(filling.fields.map { it.name } == listOf("player", "into")) { "a field to fill is a field of the event" }
    check(NameAskedDefinition.definition.toString().contains("BoundPath")) { "the event declares what it fills" }
    check(RangAction().fields.isEmpty()) { "an object event has no fields" }
}
