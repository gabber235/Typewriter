package com.typewritermc.engine.events.testing

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.elements.Entry
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Event
import com.typewritermc.events.EventReason
import com.typewritermc.events.EventShape
import com.typewritermc.events.ProtagonistJoinedEventShape
import com.typewritermc.events.ProtagonistLeftEventShape
import com.typewritermc.events.SessionArrivedEventShape
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.library.Page
import com.typewritermc.library.PageElements
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import kotlin.reflect.KClass

/** A cancelable test event whose [strength] a change verdict can alter. */
data class Poke(
    val protagonist: Protagonist = protagonist("alex"),
    val strength: Int = 1,
) : CancelableEvent

/** A second cancelable test event, so a rule about one event can be told apart from a rule about another. */
data class Shove(
    val protagonist: Protagonist = protagonist("alex"),
) : CancelableEvent

/** A test event about one connection, so a subject that is no protagonist can be told apart. */
data class Knock(
    val session: Session = Session(protagonist("alex"), SessionId("tab")),
) : Event

/** A subscribed test event without a subject: a beat a source emits for one subscription. */
data class Beat<S : Any>(
    override val subscription: S,
) : SubscribedEvent<S>

/** A beat subscription written in code: present while a handler on it can run. */
data object EveryBeat

/** A beat subscription written as content: one subscription per published entry. */
data class BeatEntry(
    override val name: String,
    override val page: Ref<PageElements.Element, Page> = testPage,
    override val placement: GraphPlacement = GraphPlacement(),
) : Entry

/** A rule entry about one cancelable event, as an extension's own entry would be. */
class GuardEntry<E : CancelableEvent>(
    override val name: String = "guard",
    override val page: Ref<PageElements.Element, Page> = testPage,
    override val placement: GraphPlacement = GraphPlacement(),
) : Entry

/** A deny reason named [code]. */
fun reason(code: String): EventReason = EventReason(code = code, message = code)

/** The shapes of the test events, as KSP generates them for real events. */
val testShapes: List<EventShape<*>> =
    listOf(
        shape<Poke>(Protagonist::class) { it.protagonist },
        shape<Shove>(Protagonist::class) { it.protagonist },
        shape<Knock>(Session::class) { it.session },
        shape<Beat<*>>(null) { null },
        shape<Said>(Protagonist::class) { it.protagonist },
        SessionArrivedEventShape(),
        ProtagonistJoinedEventShape(),
        ProtagonistLeftEventShape(),
    )

private inline fun <reified E : Event> shape(
    kind: KClass<out Identity>?,
    crossinline subject: (E) -> Identity?,
): EventShape<E> =
    object : EventShape<E> {
        override val event = E::class
        override val subjectType = kind

        override fun subject(event: E): Identity? = subject(event)

        override fun identities(event: E): List<Identity> = listOfNotNull(subject(event))
    }

private val testPage = Ref<PageElements.Element, Page>(ResourceId("page"))
