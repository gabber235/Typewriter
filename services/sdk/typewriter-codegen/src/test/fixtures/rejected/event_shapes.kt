package fixture

import com.typewritermc.events.Event
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000951")
data class Duel(
    val attacker: Protagonist,
    val defender: Protagonist,
) : Event

@com.typewritermc.events.Rule
fun Duel.announce(
    player: Protagonist, // error: Ambiguous identity for player. Use one of the event roles: attacker, defender.
) {}

data class Nudged( // error: An event is a Typewriter type, so it crosses engines as its catalog value; annotate `Nudged` with @TypewriterType.
    val player: Protagonist,
) : Event

data object Started : Event // error: An event is a Typewriter type, so it crosses engines as its catalog value; annotate `Started` with @TypewriterType.
