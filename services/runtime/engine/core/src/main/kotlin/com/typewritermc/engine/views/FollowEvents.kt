package com.typewritermc.engine.views

import com.typewritermc.events.Event
import com.typewritermc.events.SharedEvent
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.TypewriterType

/**
 * A panel user asks [protagonist] to share what they pick with one of that user's tabs. [asker] is what the game calls that
 * user, from their verified login. The player accepts with [code], which works once and only for a short while. The game
 * shows both; ignoring it is a refusal.
 */
@TypewriterType(id = "7d2f9b8a4c1e4f0d8b6a3e5c9f017b24")
data class FollowInvited(
    val protagonist: Protagonist,
    val asker: String,
    val code: String,
) : Event

/** [protagonist] accepts the invitation with [code] in the game. Whoever asked observes it and checks the code. */
@TypewriterType(id = "b94e6c1f0a7d4d3e9c258f7a6e1b3d90")
data class FollowAccepted(
    val protagonist: Protagonist,
    val code: String,
) : Event

/** [protagonist] shares what they pick with a panel tab from now on. The game tells them, and how to end it. */
@TypewriterType(id = "2c81e5d96b7f4a03a1d8f64e0b9c7352")
data class FollowStarted(
    val protagonist: Protagonist,
) : Event

/** [protagonist] stops sharing what they pick with every tab that follows them. */
@TypewriterType(id = "f03a5d7e8b2c4a69b1d47c9e2f6a8053")
data class FollowRevoked(
    val protagonist: Protagonist,
) : Event

/** Lets the panel engine hear the answer on the player's server. */
class SharesFollowAccepted : SharedEvent<FollowAccepted> {
    override val event = FollowAccepted::class
}

/** Lets the panel engine hear that the player takes it back. */
class SharesFollowRevoked : SharedEvent<FollowRevoked> {
    override val event = FollowRevoked::class
}
