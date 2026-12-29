package com.typewritermc.engine.stored.testing

import com.typewritermc.engine.stored.EngineStoredData
import com.typewritermc.engine.stored.sources
import com.typewritermc.events.Event
import com.typewritermc.events.EventKey
import com.typewritermc.events.Origin
import com.typewritermc.events.Outcome
import com.typewritermc.events.Sink
import com.typewritermc.events.Source
import com.typewritermc.events.StartsOnServer
import kotlinx.coroutines.CoroutineScope

/** Has this engine run [event], the one entry of its publication, in [scope] as a deployment does. Each start of its links calls [started]. */
fun EngineStoredData.running(
    event: StartsOnServer,
    scope: CoroutineScope,
    started: () -> Unit,
) = sources(scope, shapes = emptyList()) { event }.filter { it.subscription.isInstance(event) }.forEach { it.serve(event, started) }

@Suppress("UNCHECKED_CAST")
private fun <E : Event, S : Any> Source<E, S>.serve(
    event: StartsOnServer,
    started: () -> Unit,
) {
    val sink =
        object : Sink<E> {
            override fun decide(
                event: E,
                origin: Origin?,
                apply: (Outcome<E>) -> Unit,
            ) = started()
        }
    open(sink).changed(opened = setOf(EventKey(null, event as S)), closed = emptySet())
}
