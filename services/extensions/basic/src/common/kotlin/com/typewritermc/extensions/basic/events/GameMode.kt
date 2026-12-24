package com.typewritermc.extensions.basic.events

import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Mirror
import com.typewritermc.types.TypewriterType

/** How a player plays. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a12")
enum class GameMode { Survival, Creative, Adventure, Spectator }

/** The game mode a player has now. It has no value while the player is not on this server. */
typealias PlayerGameMode = Mirror<Protagonist, GameMode>
