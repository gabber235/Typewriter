package com.typewritermc.engine.events

import com.typewritermc.events.Context
import com.typewritermc.identity.Engine
import com.typewritermc.identity.ResourceIdentity

/**
 * The [engine] the event of a chain happened on, when that is another one than this. It is null while nothing says which
 * other one, as for an event that was sent here. A [Context] without this holds an event of the engine it runs on.
 */
internal data class EventOrigin(
    val engine: Engine?,
)

/** Where what entries gave came from, for each that took it from an event of another engine. */
private data class OutputOrigins(
    val byProducer: Map<ResourceIdentity<*>, EventOrigin>,
)

/** This context, in which what [producer] last gave came from [origin], or from the engine it runs on without one. */
internal fun Context.givenFrom(
    producer: ResourceIdentity<*>,
    origin: EventOrigin?,
): Context {
    val known = get(OutputOrigins::class)?.byProducer.orEmpty()
    val now = if (origin == null) known - producer else known + (producer to origin)
    return if (now == known) this else with(OutputOrigins(now))
}

/** Where what [producer] last gave came from, or null when that is the engine this chain runs on. */
internal fun Context.originOf(producer: ResourceIdentity<*>): EventOrigin? = get(OutputOrigins::class)?.byProducer?.get(producer)
