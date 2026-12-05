package com.typewritermc.events

import com.typewritermc.elements.Entry
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.types.ResourceId
import com.typewritermc.types.TypewriterType

/**
 * An engine claimed [session]: a join, a relog, a server move, or a return after a crash. It fires at the claim, before
 * the claim's write lands, so it also fires while the broker is unreachable, and then it may precede
 * [ProtagonistJoined]. A session whose lease expired while the player stayed connected is a new session once it is
 * written back, so this fires again. Work that must follow the connection, such as rejoining a step, belongs here,
 * because a server move keeps the session.
 */
@TypewriterType(id = SESSION_ARRIVED_TYPE_ID)
data class SessionArrived(
    val session: Session,
) : Event

/**
 * [protagonist] came online: when its session's write landed, no other session of it existed anywhere. Fired by the
 * engine that claimed the session, always after that session's [SessionArrived].
 */
@TypewriterType(id = PROTAGONIST_JOINED_TYPE_ID)
data class ProtagonistJoined(
    val protagonist: Protagonist,
) : Event

/**
 * [protagonist] is gone everywhere: its last session ended after the grace. Fired by the engine the vacated session
 * names as its last holder. Best effort, since after a crash that engine may be gone too, and the player is no longer
 * available; cleanup that must happen uses session scoped values.
 */
@TypewriterType(id = PROTAGONIST_LEFT_TYPE_ID)
data class ProtagonistLeft(
    val protagonist: Protagonist,
) : Event

/**
 * A link fired into [entry], published as [resource], for [subject], carrying the chain's [context]. Actions and steps react to it through a
 * handler on [Triggered], which the engine builds from it with its entry reader; nothing follows links on its own. It is
 * queued like any emitted event and stays on the engine that fired it; two equal starts in one tick merge into one
 * chain.
 */
data class TriggeredEvent<out E : Entry>(
    val resource: ResourceId,
    val entry: E,
    val subject: Identity,
    val context: Context,
) : Event

const val SESSION_ARRIVED_TYPE_ID = "6c2f4e8a1d3b4f7e9a0c5b8d2e4f6a13"
const val PROTAGONIST_JOINED_TYPE_ID = "8d1e3f5a7b9c4d2e8f0a1b3c5d7e9f24"
const val PROTAGONIST_LEFT_TYPE_ID = "9e2f4a6b8c0d4e3f9a1b2c4d6e8f0a35"
