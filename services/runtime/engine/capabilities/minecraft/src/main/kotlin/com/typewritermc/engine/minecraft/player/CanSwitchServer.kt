package com.typewritermc.engine.minecraft.player

import com.typewritermc.events.OfProtagonist
import com.typewritermc.types.TypewriterType

/** A server of the network, by the [name] its proxy knows it under. No server knows them all, so any name can be right. */
@JvmInline
@TypewriterType(id = SERVER_NAME_TYPE_ID)
value class ServerName(
    val name: String,
) {
    init {
        require(name.isNotBlank()) { "A server has a name." }
    }
}

/** What sending a player to another server came to. */
sealed interface SwitchResult {
    /**
     * The proxy was asked for the move. It does not say that the player arrives, or even leaves: a proxy answers this
     * server nothing about a move, and tells the player itself when one fails.
     */
    data object Requested : SwitchResult

    /** The proxy was never asked for the move, for the reason in [message], which the player may read. */
    data class Refused(
        val message: String,
    ) : SwitchResult
}

/** A live player that a proxy can move to another server. */
interface CanSwitchServer : OfProtagonist {
    /**
     * Asks the proxy to move the player to [server] and returns as soon as it was asked, while they are normally still
     * here. It is refused only before that, when there is no proxy or the proxy has no such server.
     */
    suspend fun switchTo(server: ServerName): SwitchResult
}

const val SERVER_NAME_TYPE_ID = "bfbf1ae6f74147969bf482137a187fb9"
