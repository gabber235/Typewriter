package com.typewritermc.engine.events.testing

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.events.CalendarMomentEventShape
import com.typewritermc.engine.events.DeadlinePassedEventShape
import com.typewritermc.engine.events.VariableChangedEventShape
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.EventShape
import com.typewritermc.events.ProtagonistJoinedEventShape
import com.typewritermc.events.ProtagonistLeftEventShape
import com.typewritermc.events.SessionArrivedEventShape
import com.typewritermc.events.ruleType
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/** A Minecraft player's protagonist, named for the test. */
fun protagonist(name: String): Protagonist = Protagonist(PrincipalId(PrincipalId.MINECRAFT, name))

/** A cancelable test event whose [strength] a change verdict can alter. */
data class Poke(
    val protagonist: Protagonist = protagonist("alex"),
    val strength: Int = 1,
) : CancelableEvent

/** A second cancelable test event, so a rule about one event can be told apart from a rule about another. */
data class Shove(
    val protagonist: Protagonist = protagonist("alex"),
) : CancelableEvent

/** A test event about one session rather than a protagonist, as a connection's own events are. */
data class Knock(
    val session: Session,
) : Event

/** A rule entry about one cancelable event, as an extension's own entry would be. */
class GuardEntry<E : CancelableEvent>(
    override val name: String = "guard",
    override val page: Ref<PageElements.Element, Page> = testPage,
    override val placement: GraphPlacement = GraphPlacement(),
) : Entry

/** A deny reason named [code]. */
fun reason(code: String): EventReason = EventReason(code = code, message = code)

/** The core session events' generated shapes, as every engine loads them. */
val sessionShapes: List<EventShape<*>> = listOf(SessionArrivedEventShape(), ProtagonistJoinedEventShape(), ProtagonistLeftEventShape())

data class Duel(
    val attacker: Protagonist,
    val defender: Protagonist,
) : Event

/** The shapes of the test events, as KSP generates them for real events, and those core declares. */
val testShapes: List<EventShape<*>> =
    listOf(
        object : EventShape<Duel> {
            override val event = Duel::class
            override val identityTypes = mapOf("attacker" to Protagonist::class.ruleType(), "defender" to Protagonist::class.ruleType())

            override fun subject(event: Duel): Identity? = null

            override fun identities(event: Duel) = mapOf("attacker" to event.attacker, "defender" to event.defender)
        },
        shape<Poke>(Protagonist::class) { it.protagonist },
        shape<Shove>(Protagonist::class) { it.protagonist },
        shape<Said>(Protagonist::class) { it.protagonist },
        shape<Announced>(Engine::class) { it.engine },
        shape<Knock>(Session::class) { it.session },
    ) + sessionShapes + VariableChangedEventShape() + DeadlinePassedEventShape() + CalendarMomentEventShape()

private inline fun <reified E : Event> shape(
    kind: KClass<out Identity>?,
    crossinline subject: (E) -> Identity?,
): EventShape<E> =
    object : EventShape<E> {
        override val event = E::class
        override val subjectType = kind
        override val identityTypes = kind?.let { mapOf("subject" to it.ruleType()) }.orEmpty()

        override fun subject(event: E): Identity? = subject(event)

        override fun identities(event: E): Map<String, Identity> = subject(event)?.let { mapOf("subject" to it) }.orEmpty()
    }

private val testPage = Ref<PageElements.Element, Page>(ResourceId("page"))
