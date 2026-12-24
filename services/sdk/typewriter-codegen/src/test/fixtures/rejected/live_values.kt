package fixture

import com.typewritermc.events.Event
import com.typewritermc.events.HasChat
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

class Megaphone : HasChat {
    override fun send(message: String) = Unit
}

@Rule
fun Moved.loud(
    chat: Megaphone, // error: A live writer only samples, so it cannot take something that acts on the game.
): Speed = Speed(player, 1.0)

@Rule
fun Moved.echo(
    speed: Speed, // error: A live writer cannot read a live or stored value. Work one value out from others in a derive.
): Pace = Pace(player, speed.value)

@Rule
fun Moved.remembered(
    record: Record, // error: A live writer cannot read a live or stored value. Work one value out from others in a derive.
): Pace = Pace(player, record.best)

@TypewriterType(id = "a0000000000000000000000000000890")
data class Pace(@Key val player: Protagonist, val value: Double) : Live

@TypewriterType(id = "a0000000000000000000000000000891")
data class Record(@Key val player: Protagonist, val best: Double) : Stored

@TypewriterType(id = "not a uuid")
data class Misnamed(@Key val player: Protagonist, val value: Double) : Live // error: Typewriter type ids must be UUIDs.

@Rule fun Moved.misnamed(): Misnamed = Misnamed(player, 1.0)

@Rule suspend fun Added<Misnamed>.told() = Unit // error: A subscribed event's subscription must be a Typewriter type object or an entry type.

@TypewriterType(id = "a0000000000000000000000000000892")
data class Drifting(
    @Key var player: Protagonist, // error: A live value is a snapshot, so its properties must be val.
    var value: Double, // error: A live value is a snapshot, so its properties must be val.
) : Live

@TypewriterType(id = "a0000000000000000000000000000893")
data class Beside(@Key val player: Protagonist, @Key val other: Protagonist) : Live

@Rule fun Moved.beside(): Beside? = null // error: A live writer that can return null must be told every key: Beside.other is not in its event or parameters.

@Rule suspend fun Speed.slowly(): Pace = Pace(player, value) // error: A live rule is worked out again whenever what it reads changes, so it cannot suspend.

@Rule fun Speed.counted(): Int = value.toInt() // error: A rule on a live value returns a live value.

@Rule
fun Speed.shouted(
    chat: Megaphone, // error: A live rule takes only identities and live values.
): Pace = Pace(player, value)

@Rule
fun Speed.together(
    beside: Beside, // error: A live rule reads values of the keys its result has, and Pace does not have Beside.other.
): Pace = Pace(player, value)

@Rule fun Speed.nearby(): Beside? = null // error: A live rule must be told every key: Beside.other is not in its parameters.
