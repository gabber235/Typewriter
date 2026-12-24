package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.events.Event
import com.typewritermc.expression.literal
import com.typewritermc.identity.Protagonist
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.emit
import com.typewritermc.types.Resource
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000974")
data class SayTo(
    val player: Protagonist,
    val text: String,
) : Event

@TypewriterType(id = "a0000000000000000000000000000975")
data class Letter(
    val body: String,
) : Resource

object LetterEditor : Authoring {
    val inspector = LetterDefinition.presentation {
        button(
            label = literal("Another type as the player"),
            action = emit(SayToAction(player = expressions.body, text = expressions.body)), // error: was expected
        )
        button(
            label = literal("A forgotten field"),
            action = emit(SayToAction(player = context.read(EditorContext.targetProtagonist))), // error: No value passed for parameter 'text'
        )
        button(
            label = literal("A resource is no event"),
            action = emit(LetterAction(body = expressions.body)), // error: Unresolved reference 'LetterAction'
        )
    }
}
