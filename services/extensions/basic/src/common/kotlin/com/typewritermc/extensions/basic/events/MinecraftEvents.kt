package com.typewritermc.extensions.basic.events

import com.typewritermc.elements.Entry
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Event
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterRecordContract
import com.typewritermc.types.TypewriterType

/**
 * [protagonist] joined this server: a first join, a rejoin within the vacancy, or a move from another server. The engine
 * holds the player's session from the join on, before this is decided, so it reaches the player's handlers.
 */
@TypewriterType(id = PLAYER_JOIN_TYPE_ID)
@TypewriterDisplay(
    name = "On player join",
    description = "A player joins the server.",
    icon = "fluent:person-add-20-filled",
    color = Color.Hex.YELLOW,
)
data class PlayerJoin(
    val protagonist: Protagonist,
) : Event

/** [protagonist] sent [message] in chat; denying it keeps the message from being sent. */
@TypewriterType(id = PLAYER_CHAT_TYPE_ID)
@TypewriterDisplay(
    name = "On player chat",
    description = "A player sends a chat message. You can check the words without the colours.",
    icon = "fluent:note-48-filled",
    color = Color.Hex.YELLOW,
)
data class PlayerChat(
    val protagonist: Protagonist,
    val message: String,
) : CancelableEvent

/**
 * One server tick, emitted for [subscription] each time its interval comes round, counted from the tick its demand
 * opened ([TickSchedule]). A tick has no subject, so a handler asking for a protagonist runs once for every player this
 * engine holds; it takes only after handlers.
 *
 * ```kotlin
 * @Rule
 * fun Tick<EveryTick>.animate(protagonist: Protagonist, chat: HasChat) = ...
 * ```
 */
@TypewriterType(id = TICK_TYPE_ID)
data class Tick<S : TickSubscription>(
    override val subscription: S,
    override val resource: ResourceIdentity<Entry>?,
) : SubscribedEvent<S>

/**
 * A subscription of [Tick]: a Kotlin object for a handler written in code, or an entry type for content, one
 * subscription per published entry. The tick source fires each once every [interval] ticks from the tick it went live, also
 * when the entry is published again with the same interval. Another interval counts from the publication that brought it.
 */
@TypewriterRecordContract
interface TickSubscription {
    /** How many server ticks lie between two ticks of this subscription; below 1 counts as 1. */
    val interval: Int
}

/** Every server tick. */
@TypewriterType(id = EVERY_TICK_TYPE_ID)
@TypewriterDisplay(name = "Every tick", description = "Runs 20 times a second at normal server speed.", icon = "mdi:clock-fast")
data object EveryTick : TickSubscription {
    override val interval: Int get() = 1
}

const val PLAYER_JOIN_TYPE_ID = "12c1bb17453f4be0a31bad22de504af0"
const val PLAYER_CHAT_TYPE_ID = "8f1c608a1bb147cea41747249b76b13a"
const val TICK_TYPE_ID = "5af7fbec5e5041f7b7db935cc7c6f2c2"
const val EVERY_TICK_TYPE_ID = "ff1edd4d9eda4492ba8938f8b80a1bdb"
