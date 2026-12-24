@file:JvmName("PresentationWatches")

package fixture

import com.typewritermc.discovery.Authoring
import com.typewritermc.events.Event
import com.typewritermc.expression.field
import com.typewritermc.expression.literal
import com.typewritermc.expression.orElse
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.presentation.EditorContext
import com.typewritermc.stored.Key
import com.typewritermc.types.Resource
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000977")
data class Mood(@Key val player: Protagonist, val word: String) : Live

@TypewriterType(id = "a0000000000000000000000000000978")
data class Bond(@Key val player: Protagonist, @Key val friend: Protagonist, val word: String) : Live

@TypewriterType(id = "a0000000000000000000000000000979")
data class LetterPicked(val player: Protagonist, val letter: ResourceId, val word: String) : Event

@TypewriterType(id = "a000000000000000000000000000097a")
data class Letter(
    val body: String,
) : Resource

object LetterEditor : Authoring {
    val inspector = LetterDefinition.presentation {
        val target = context.read(EditorContext.targetProtagonist)
        // One value: every key is given, and the target may still be missing.
        watch(MoodKey(player = target)) {
            loading { text(literal("Reading the mood")) }
            present { mood -> text(mood.word.orElse(literal(""))) }
            absent { text(literal("No mood")) }
            unavailable { reason -> text(reason) }
        }
        // Every value, and every value of one key.
        watch(MoodAll()) {
            each { mood -> text(mood.word.orElse(literal(""))) }
            absent { text(literal("Nobody has a mood")) }
        }
        watch(BondAll(player = target)) {
            present { bonds -> repeated<Bond, Bond>(bonds) { text(literal("A bond")) } }
            absent { text(literal("No bonds")) }
        }
        picks {
            on(LetterPickedDefinition) { pick -> navigate(pick.letter) }
        }
    }
}

fun main(args: Array<String>) {
    val player = literal("a letter").field<Protagonist>("sender")
    check(MoodKey(player = player).type == MoodDefinition.id) { "a watch names its live type" }
    check(BondKey(player = player, friend = player).keys.keys.toList() == listOf("player", "friend")) { "every key, in order" }
    check(BondAll().keys.isEmpty()) { "all of them leaves every key open" }
    check(BondAll(friend = player).keys.keys == setOf("friend")) { "a collection binds the keys it is given" }
    val runtimeKey: LiveKey<Mood> = MoodKey(player = Protagonist(PrincipalId("minecraft", "alex")))
    check(runtimeKey.keys.size == 1) { "a rule still names a value by its identities" }
}
