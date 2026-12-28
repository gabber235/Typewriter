package com.typewritermc.events

import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.Session
import com.typewritermc.types.TypewriterType

/**
 * An engine claimed [session]: a join, a relog, a server move, or a return after a crash or a reload. It fires at the
 * claim, before the claim's write lands, so it also fires while the broker is unreachable, and then it may precede
 * [ProtagonistJoined]. A session whose key expired while its protagonist stayed connected is a new session once its
 * engine writes it back, so this fires again. Work that must follow the connection, such as rejoining a step, belongs
 * here, because a server move keeps the session and never fires [ProtagonistJoined].
 */
@TypewriterType(id = SESSION_ARRIVED_TYPE_ID)
data class SessionArrived(
    @property:EventSubject val session: Session,
    val protagonist: Protagonist = session.protagonist,
) : Event

/**
 * [protagonist] came online: it had no live session anywhere when its first session began. Fired by the engine that
 * claimed that session, always after the session's [SessionArrived], once the claim's write landed and the engine read
 * the protagonist's other sessions. Of two sessions that begin at once on two engines, the one that began first fires
 * it, and while the engines' views of the bucket lag behind each other both may.
 */
@TypewriterType(id = PROTAGONIST_JOINED_TYPE_ID)
data class ProtagonistJoined(
    val protagonist: Protagonist,
) : Event

/**
 * [protagonist] is gone everywhere: its last session ended once its vacancy passed. Fired by the engine its last session
 * names as the one that left it, which no longer holds the protagonist, so what it runs cannot reach the player. Best
 * effort: after a crash or a server stop no engine is left to see it. Cleanup that must always happen uses session
 * scoped values, which end with the session.
 */
@TypewriterType(id = PROTAGONIST_LEFT_TYPE_ID)
data class ProtagonistLeft(
    val protagonist: Protagonist,
) : Event

const val SESSION_ARRIVED_TYPE_ID = "ad4c4c4b79c54d0db68f9c1522a14c18"
const val PROTAGONIST_JOINED_TYPE_ID = "ac96c2f0502e4ed68d832e8e35d97b3b"
const val PROTAGONIST_LEFT_TYPE_ID = "ca937169bdd643d18fe6ed64a6fc3fcc"
