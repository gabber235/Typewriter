package com.typewritermc.extensions.basic.events

import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Event
import com.typewritermc.events.SubscribedEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/**
 * [player] joined this server: a first join, a rejoin within the vacancy, or a move from another server. The engine
 * claims the player's session at the join, before this is decided, so it reaches the player's handlers.
 */
@TypewriterType(id = PLAYER_JOIN_TYPE_ID)
data class PlayerJoin(
    val player: Protagonist,
) : Event

/** [player] left this server; it is decided while this engine still holds the player's session. */
@TypewriterType(id = PLAYER_QUIT_TYPE_ID)
data class PlayerQuit(
    val player: Protagonist,
) : Event

/** [player] sent [message] in chat; denying it keeps the message from being sent. */
@TypewriterType(id = PLAYER_CHAT_TYPE_ID)
data class PlayerChat(
    val player: Protagonist,
    val message: String,
) : CancelableEvent

/** [player] broke a block of [material] (its namespaced key, such as `minecraft:stone`); denying it keeps the block. */
@TypewriterType(id = BLOCK_BREAK_TYPE_ID)
data class BlockBreak(
    val player: Protagonist,
    val material: String,
) : CancelableEvent

/**
 * One server tick, emitted for [subscription] each time its interval comes round, counted from the tick the subscription
 * went live ([TickSchedule]). A tick has no subject, so a handler asking
 * for a protagonist runs once per player online on this server; it takes only after handlers.
 *
 * ```kotlin
 * @Handler
 * fun Tick<EveryTick>.animate(protagonist: Protagonist, chat: HasChat) = ...
 * ```
 */
data class Tick<S : TickSubscription>(
    override val subscription: S,
) : SubscribedEvent<S>

/**
 * A subscription of [Tick]: a Kotlin object for a handler written in code, or an entry type for content (one
 * subscription per published entry). The Paper source fires each once every [interval] ticks from the tick it went live.
 */
interface TickSubscription {
    /** How many server ticks lie between two ticks of this subscription; below 1 counts as 1. */
    val interval: Int
}

/** Every server tick. */
data object EveryTick : TickSubscription {
    override val interval: Int = 1
}

const val PLAYER_JOIN_TYPE_ID = "12c1bb17453f4be0a31bad22de504af0"
const val PLAYER_QUIT_TYPE_ID = "92855432174a4bdeb03255ebd570210e"
const val PLAYER_CHAT_TYPE_ID = "8f1c608a1bb147cea41747249b76b13a"
const val BLOCK_BREAK_TYPE_ID = "475e1dc22530469b8eed295a8581f03e"
