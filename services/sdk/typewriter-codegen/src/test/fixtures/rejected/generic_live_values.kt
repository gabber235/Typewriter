package fixture

import com.typewritermc.authoring.BoundPath
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Rule
import com.typewritermc.formula.Var
import com.typewritermc.game.GameValue
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.live.Live
import com.typewritermc.live.Mirror
import com.typewritermc.live.Shown
import com.typewritermc.live.ShownHere
import com.typewritermc.live.Watched
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Key
import com.typewritermc.types.Ref
import com.typewritermc.types.TypewriterType

@TypewriterType(id = "a0000000000000000000000000000a11")
data class Stepped(val player: Protagonist) : Event

@Rule fun Stepped.bare(): Mirror<Protagonist, Double> = Mirror(player, 1.0) // error: A mirror is read by the name of its value, and Double says nothing about itself. Give it a live record of its own.

@TypewriterType(id = "a0000000000000000000000000000a14")
data class Place(val x: Double)

@Rule fun Stepped.nameless() = Mirror(player, Place(1.0)) // error: Formulas know a Mirror by its alias. Declare `typealias ProtagonistPlace = Mirror<Protagonist, Place>` in the common source part and return ProtagonistPlace.

typealias Of<V> = Mirror<Protagonist, V>

@Rule fun Stepped.partly(): Of<Place> = Mirror(player, Place(1.0)) // error: A live value names each of its type arguments.

typealias PlayerNumber = Mirror<Protagonist, Double> // error: A mirror is read by the name of its value, and Double says nothing about itself. Give it a live record of its own.

@Rule fun Stepped.open(): Mirror<Protagonist, *>? = null // error: A live value names each of its type arguments.

@Rule fun Stepped.watching(): Watched<Boolean>? = null // error: The engine works out what a watched formula gives, so no rule returns it.

@Rule fun Stepped.showing(): Shown<GameValue, Boolean>? = null // error: The engine works out what overrides show, so no rule returns it.

@Rule fun Stepped.showingHere(): ShownHere<GameValue, Boolean>? = null // error: The engine works out what overrides show, so no rule returns it.

data class Kept<T>(
    @Key val at: BoundPath<Var<T, *>>, // error: A live key must be one identity.
    val value: T,
) : Live

@TypewriterType(id = "a0000000000000000000000000000a13")
data class DoorEntry(
    override val page: Ref<PageElements.Element, Page>,
    override val name: String = "",
    override val placement: GraphPlacement = GraphPlacement(),
    val open: Var<Boolean, InteractionContext>,
    val locked: Var<Boolean, InteractionContext>,
) : Entry

@Rule suspend fun Changed<Watched<Boolean>>.unnamed() = Unit // error: A handler on a watched formula takes one Candidate, whose formula it watches.

@Rule
suspend fun Changed<Watched<Boolean>>.torn(
    door: Candidate<DoorEntry>, // error: DoorEntry has more than one Boolean formula to watch: open, locked.
) = Unit

@Rule
suspend fun Changed<Watched<Int>>.missing(
    door: Candidate<DoorEntry>, // error: DoorEntry has no Int formula to watch.
) = Unit

@Rule
suspend fun Stepped.peeking(
    watched: Watched<Boolean>, // error: What a watched formula gives is told by its Added, Changed and Removed.
) = Unit
