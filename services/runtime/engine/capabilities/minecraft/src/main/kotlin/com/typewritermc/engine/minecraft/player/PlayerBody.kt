package com.typewritermc.engine.minecraft.player

import com.typewritermc.events.OfProtagonist
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.game.EndsAtOnce
import com.typewritermc.game.FOR_A_PLAYER
import com.typewritermc.game.GameValue
import com.typewritermc.game.ownOf
import com.typewritermc.identity.Protagonist
import com.typewritermc.live.Live
import com.typewritermc.stored.Key
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// What a player can do in the world: how they play and whether they can walk away.

/** How a player plays. */
@TypewriterType(id = "01b2c4a1-6e10-7c35-9a41-5d0f4be27a12")
enum class GameMode { Survival, Creative, Adventure, Spectator }

/** The game mode [protagonist] has once no override gives them another. It has no value while the player is not on this server. */
@TypewriterType(id = "0c4a3e7f5d8b4c0f9b6e21d7a8f35c94")
data class OwnGameMode(
    @Key val protagonist: Protagonist,
    val value: GameMode,
) : Live

/** The game mode a player plays in. */
@TypewriterType(id = "7d1f0b8c2e634a97b5c84f60d3a91e27")
@TypewriterDisplay(
    name = "Game Mode",
    description = "How a player plays. Afterwards they have the mode they had before, or the one something else gave them meanwhile.",
    icon = "mdi:gamepad-variant",
    color = "#FB8C00",
)
data class PlayedGameMode(
    override val name: String = "gameMode",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<GameMode> = ownOf("ownGameMode"),
) : GameValue

/** Whether a player is kept where they are. They can still look around, and fall when nothing is under them. */
@EndsAtOnce
@TypewriterType(id = "e95a6b3d04c74f1c8a2f7e1960bd43c8")
@TypewriterDisplay(
    name = "Locked in Place",
    description = "Keeps a player where they are. They can still look around.",
    icon = "mdi:lock-outline",
    color = "#8E24AA",
)
data class PlayerLocked(
    override val name: String = "locked",
    override val keys: List<Parameter> = FOR_A_PLAYER,
    override val holds: OneValue<Boolean> = OneValue(Var.Value(false)),
) : GameValue

/** A live player who can be given another game mode for a while. */
interface HasGameMode : OfProtagonist {
    /**
     * Makes the player play as [mode], and gives them back their own when it is null. When something else gives them a mode
     * meanwhile, that becomes their own.
     */
    suspend fun playAs(mode: GameMode?)
}

/** A live player who can be kept where they are. */
interface CanBeLocked : OfProtagonist {
    suspend fun lock(locked: Boolean)
}
