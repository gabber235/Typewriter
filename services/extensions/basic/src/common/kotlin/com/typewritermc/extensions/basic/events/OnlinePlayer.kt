package com.typewritermc.extensions.basic.events

import com.typewritermc.events.ExposedLive
import com.typewritermc.events.Origin
import com.typewritermc.identity.Identity
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.stored.Key
import com.typewritermc.types.TypewriterType

/**
 * A player connected through [session], with the [name] they show now. Two connections of one player are two values. It
 * has no value once the connection ends.
 */
@TypewriterType(id = "3c5b0f7e2d914a6c8f1e7a9b4d602c35")
data class OnlinePlayer(
    @Key val session: Session,
    val name: String,
) : Live

/** Lets every member of the organization see who is online, to choose who an action is for. */
class OnlinePlayersInPanel : ExposedLive<OnlinePlayer> {
    override val live = OnlinePlayer::class

    override suspend fun permits(
        viewer: Origin,
        bound: Map<String, Identity>,
    ): Boolean = viewer.principal.kind == PrincipalId.USER
}
