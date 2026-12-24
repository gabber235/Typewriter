package com.typewritermc.engine.panel

import com.typewritermc.engine.observation.EventWatch
import com.typewritermc.engine.observation.LiveQuery
import com.typewritermc.engine.observation.Mirrored
import com.typewritermc.engine.observation.Observation
import com.typewritermc.engine.observation.Observations
import com.typewritermc.engine.observation.Observed
import com.typewritermc.engine.observation.Watch
import com.typewritermc.events.Event
import com.typewritermc.events.Origin
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveKey
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.consumeAsFlow
import skirout.editor.v1.watch.ContentReport
import kotlin.reflect.KClass

/**
 * What players do on other engines, without those engines: a watch is confirmed at once, hears only what happens while it
 * is open and nothing once it is closed, as [Observations] promises.
 */
internal class FakeObservations : Observations {
    private val events = mutableListOf<Heard<*>>()
    private val values = mutableListOf<Values>()

    /** How many watches are open. */
    val open: Int get() = events.size + values.size

    /** [player] causes [event] on their server. [origin] is the connection the server vouches for. */
    fun raise(
        event: Event,
        subject: Protagonist,
        origin: Session?,
        occurrence: String,
    ) = events.filter { it.event == event::class && it.subject == subject }.forEach { it.hear(event, origin, occurrence) }

    /** Nobody holds [subject] anymore. */
    fun leave(subject: Protagonist) =
        events
            .filter { it.subject == subject }
            .forEach { it.state.value = Observation.Unavailable(Observation.Reason.NO_PRODUCER) }

    fun values(state: Observation<List<Mirrored<Live>>>) = values.forEach { it.state.value = state }

    override fun <T : Live> watch(key: LiveKey<T>): Watch<Observation<Mirrored<T>>> = error("A view asks for values by query.")

    @Suppress("UNCHECKED_CAST")
    override fun <T : Live> watch(query: LiveQuery<T>): Watch<Observation<List<Mirrored<T>>>> =
        Values().also(values::add) as Watch<Observation<List<Mirrored<T>>>>

    override fun <E : Event> watchElsewhere(
        event: KClass<E>,
        subject: Identity,
    ): EventWatch<E> = Heard(event, subject, "watch ${events.size}").also(events::add)

    override val engines = MutableStateFlow<Map<EngineId, ContentReport>>(emptyMap())

    private inner class Values : Watch<Observation<List<Mirrored<Live>>>> {
        override val state = MutableStateFlow<Observation<List<Mirrored<Live>>>>(Observation.Loading)

        override fun close() {
            values -= this
        }
    }

    private inner class Heard<E : Event>(
        val event: KClass<E>,
        val subject: Identity,
        override val id: String,
    ) : EventWatch<E> {
        private val buffer = Channel<Observed<E>>(Channel.UNLIMITED)
        override val state = MutableStateFlow<Observation<Unit>>(Observation.Present(Unit))
        override val occurrences = buffer.consumeAsFlow()

        @Suppress("UNCHECKED_CAST")
        fun hear(
            event: Event,
            origin: Session?,
            occurrence: String,
        ) {
            buffer.trySend(Observed(occurrence, event as E, origin?.let { Origin(it, it.protagonist.principal) }, EngineId("engine-a")))
        }

        override fun close() {
            events -= this
            buffer.cancel()
        }
    }
}
