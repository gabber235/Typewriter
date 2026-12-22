package fixture

import com.typewritermc.events.Event
import com.typewritermc.events.Outcome
import com.typewritermc.events.Rule
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.stored.Added
import com.typewritermc.stored.Key
import com.typewritermc.stored.Stored
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000889")
data class Moved(val player: Protagonist) : Event

@TypewriterType(id = "a000000000000000000000000000088a")
data class Speed(@Key val player: Protagonist, val value: Double) : Live

@TypewriterType(id = "a000000000000000000000000000088b")
data class Keyless(val value: Double) : Live // error: A live value needs a @Key field that says whose value it is.

@TypewriterType(id = "a000000000000000000000000000088c")
data class NamedKey(
    @Key val player: String, // error: A live key must be one identity.
    val value: Double,
) : Live

@TypewriterType(id = "a000000000000000000000000000088d")
data class Both(@Key val player: Protagonist, val value: Double) : Live, Stored // error: A value is either live or stored.

@TypewriterType(id = "a000000000000000000000000000088e")
class Loose(@Key val player: Protagonist) : Live // error: A live value must be a concrete data class with a Typewriter type id.

@Rule suspend fun Moved.slow(): Speed = Speed(player, 1.0) // error: A live writer runs on the thread that owns the players, so it cannot suspend.

@Rule fun Added<Speed>.again(): Speed = value // error: A live writer takes an event a source raises.

@Rule
fun Moved.late(
    outcome: Outcome<Moved>, // error: A live writer takes identities and values; it runs for a key, not for an occurrence.
): Speed = Speed(player, 1.0)
