package com.typewritermc.events

import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

/**
 * A link fired into [entry], published as [resource], for [identity]: the identity the chain runs for, which is the event's
 * subject, or null when the chain is about nobody and the link filled in no player. Actions and steps react to it through a handler on
 * [Triggered], which the engine builds from it, the chain's context and its entry reader; nothing follows links on its
 * own. It is queued like any emitted event, with the chain's context beside it the way an [Origin] travels beside an
 * event: the context belongs to the chain, which a running step keeps adding to, and the event that started the chain
 * is one of its records, so this event holds only catalog values. Two equal starts with equal context in one tick merge
 * into one chain when the same player caused the two events whose links they are, see [Origin].
 */
@TypewriterType(id = TRIGGERED_EVENT_TYPE_ID)
data class TriggeredEvent<out E : Entry>(
    val resource: ResourceIdentity<E>,
    val entry: E,
    @property:EventSubject val identity: Identity?,
) : Event

const val TRIGGERED_EVENT_TYPE_ID = "c9898eb0b09646309dcd69ee36d72177"
