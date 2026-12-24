package fixture

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.bind
import com.typewritermc.elements.Entry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.HandlerSubscription
import com.typewritermc.events.InteractionContext
import com.typewritermc.events.Param
import com.typewritermc.events.Rule
import com.typewritermc.events.RuleInput
import com.typewritermc.formula.Var
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import com.typewritermc.live.Mirror
import com.typewritermc.live.Watched
import com.typewritermc.stored.Changed
import com.typewritermc.stored.Key
import com.typewritermc.stored.StoredSubscription
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType
import kotlin.reflect.typeOf

@TypewriterType(id = "a0000000000000000000000000000a01")
data class Spot(val x: Double, val y: Double)

typealias PlayerSpot = Mirror<Protagonist, Spot>
typealias SessionSpot = Mirror<Session, Spot>

@TypewriterType(id = "a0000000000000000000000000000a02")
data class Walked(val player: Protagonist, val to: Spot) : Event

@TypewriterType(id = "a0000000000000000000000000000a03")
data class Connected(val session: Session, val to: Spot) : Event

@TypewriterType(id = "a0000000000000000000000000000a04")
data class Height(@Key val player: Protagonist, val value: Double) : Live

@Rule fun Walked.spot(): PlayerSpot = Mirror(player, to)

@Rule fun Connected.spot(): SessionSpot? = null

@Rule fun PlayerSpot.height(): Height = Height(key, value.y)

@Rule suspend fun Changed<PlayerSpot>.moved() = Unit

@Rule suspend fun Changed<SessionSpot>.wandered() = Unit

@TypewriterType(id = "a0000000000000000000000000000a05")
data class AlarmEntry(
    override val page: Ref<PageElements.Element, Page>,
    override val name: String = "",
    override val placement: GraphPlacement = GraphPlacement(),
    val armed: Var<Boolean, InteractionContext>,
    val volume: Var<Int, InteractionContext>,
) : Entry

@Rule suspend fun Changed<Watched<Boolean>>.ring(alarm: Candidate<AlarmEntry>) = Unit

@Rule suspend fun Changed<Watched<Int>>.tune(alarm: Candidate<AlarmEntry>) = Unit

fun main(args: Array<String>) {
    val alex = Protagonist(PrincipalId("minecraft", "alex"))
    val shape = MirrorProtagonistSpotLiveShape()

    check(shape.type == typeOf<PlayerSpot>())
    check(shape.inputs == listOf(RuleInput("key", typeOf<Protagonist>())))
    check(shape.key(Mirror(alex, Spot(1.0, 2.0))) == LiveKey<PlayerSpot>(shape.declaration, mapOf("key" to alex)))
    check(shape.declaration != MirrorSessionSpotLiveShape().declaration) { "each kind of mirror is a live type of its own" }

    check(Walked_spotHandler().declaration == shape.declaration)
    check(Walked_spotHandler().write(Walked(alex, Spot(1.0, 2.0)), emptyList()) == Mirror(alex, Spot(1.0, 2.0)))
    check(MirrorProtagonistSpot_heightRule().receiver == typeOf<PlayerSpot>())
    check(ChangedMirrorProtagonistSpot_movedHandler().subscription == HandlerSubscription.Object(StoredSubscription(shape.declaration)))
    check(MirrorProtagonistSpotGeneratedLiveReader().functions.single().name == "spot")
    check(MirrorSessionSpotGeneratedLiveReader().functions.single().name == "spot")

    val watched = WatchedBooleanLiveShape()
    check(watched.declaration != WatchedIntLiveShape().declaration)
    check((ChangedWatchedBoolean_ringHandler().params.single() as Param.Candidate).watches === AlarmEntryFields.armed)
    check((ChangedWatchedInt_tuneHandler().params.single() as Param.Candidate).watches === AlarmEntryFields.volume)

    fun key(entry: String) = watched.key(Watched(AlarmEntryFields.armed.bind(ResourceId(entry)), alex, true))
    check(key("bell") == key("bell")) { "a formula at one place is one value, however often it is bound" }
    check(key("bell") != key("siren"))
    check(key("bell").owner == alex)
}
