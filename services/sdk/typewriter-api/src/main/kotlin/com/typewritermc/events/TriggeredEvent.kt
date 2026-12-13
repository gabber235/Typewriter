package com.typewritermc.events

import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.types.ResourceId

/**
 * A link fired into [entry], published as [resource], for [subject], carrying the chain's [context]. Actions and steps
 * react to it through a handler on [Triggered], which the engine builds from it with its entry reader; nothing follows
 * links on its own. It is queued like any emitted event and stays on the engine that fired it; two equal starts in one
 * tick merge into one chain.
 */
data class TriggeredEvent<out E : Entry>(
    val resource: ResourceId,
    val entry: E,
    val subject: Identity,
    val context: Context,
) : Event
