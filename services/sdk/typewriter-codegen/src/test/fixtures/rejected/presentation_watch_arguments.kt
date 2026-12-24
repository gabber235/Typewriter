package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.events.Event
import com.typewritermc.expression.literal
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.presentation.EditorContext
import com.typewritermc.presentation.emit
import com.typewritermc.stored.Key
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a000000000000000000000000000097b")
data class Bond(@Key val player: Protagonist, @Key val friend: Protagonist, val word: String) : Live

@TypewriterType(id = "a000000000000000000000000000097c")
data class LetterPicked(val player: Protagonist, val letter: ResourceId, val word: String) : Event

@TypewriterType(id = "a000000000000000000000000000097d")
data class Letter(
    val body: String,
) : Resource

object LetterEditor : Authoring {
    val inspector = LetterDefinition.presentation {
        val target = context.read(EditorContext.targetProtagonist)
        // Another type as the key.
        watch(BondKey(player = expressions.body, friend = target)) { } // error: None of the following candidates is applicable
        watch(BondAll(player = expressions.body)) { } // error: 'Expr<Protagonist, MissingPolicy>
        // A forgotten key.
        watch(BondKey(player = target)) { } // error: None of the following candidates is applicable // error: No value passed for parameter 'friend'
        // A field that is no key.
        watch(BondAll(word = expressions.body)) { } // error: No parameter with name 'word' found
        // A watched key is no action.
        button(label = literal("Send"), action = emit(BondKey(player = target, friend = target))) // error: was expected
        // A resource and a live value have no live key and no pick.
        watch(LetterKey(body = expressions.body)) { } // error: Unresolved reference 'LetterKey'
        picks {
            on(LetterDefinition) { notify(literal("Picked")) } // error: actual type is 'LetterDefinition', but 'PickableEvent // error: Cannot infer type for type parameter 'Scope' // error: Cannot infer type for type parameter 'Scope'
            on(BondDefinition) { notify(literal("Picked")) } // error: actual type is 'BondDefinition', but 'PickableEvent // error: Cannot infer type for type parameter 'Scope' // error: Cannot infer type for type parameter 'Scope'
            // A field of another type is no destination.
            on(LetterPickedDefinition) { pick -> navigate(pick.word) } // error: was expected
            // What a player picks never changes anything.
            on(LetterPickedDefinition) { pick -> emit(LetterPickedAction(target, pick.letter, pick.word)) } // error: expected 'PickReaction'
        }
    }
}
