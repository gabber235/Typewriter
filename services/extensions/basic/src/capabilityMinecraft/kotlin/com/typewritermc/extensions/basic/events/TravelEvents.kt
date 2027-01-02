package com.typewritermc.extensions.basic.events

import com.typewritermc.engine.minecraft.block.BlockState
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.events.CancelableEvent
import com.typewritermc.events.Event
import com.typewritermc.identity.Protagonist
import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterDisplay
import com.typewritermc.types.TypewriterType

// How players get from one place to another. Walking, teleporting and respawning are separate events. Going to another
// world is a ChangeWorld beside the Teleport or PlayerRespawn that does it.

/**
 * [protagonist] moved on their own, by walking, falling or riding, [from] one point [to] another; only looking around is no
 * move. [ground] is the block right under their feet at [to]: air during a jump, and null where the world is not loaded.
 * Denying it puts the player back. It happens many times a second for everyone who moves.
 */
@TypewriterType(id = PLAYER_MOVE_TYPE_ID)
@TypewriterDisplay(
    name = "On player move",
    description = "A player changes position. Turning in place does not count.",
    icon = "material-symbols:directions-walk",
    color = Color.Hex.YELLOW,
)
data class PlayerMove(
    val protagonist: Protagonist,
    val from: Position,
    val to: Position,
    val ground: BlockState?,
) : CancelableEvent

/** What teleports a player. [Consumable] is an eaten item such as a chorus fruit. [Other] is a cause Typewriter has no name for. */
@TypewriterType(id = TELEPORT_CAUSE_TYPE_ID)
enum class TeleportCause {
    EnderPearl,
    Command,
    Plugin,
    NetherPortal,
    EndPortal,
    EndGateway,
    Spectate,
    Consumable,
    Dismount,
    ExitBed,
    Other,
}

/**
 * [protagonist] teleported [from] one place [to] another, in the same world or not, because of [cause]; denying it keeps them
 * where they are.
 */
@TypewriterType(id = TELEPORT_TYPE_ID)
@TypewriterDisplay(
    name = "On teleport",
    description = "A player teleports, for example through a portal or with an ender pearl.",
    icon = "mdi:map-marker-right",
    color = Color.Hex.YELLOW,
)
data class Teleport(
    val protagonist: Protagonist,
    val from: Position,
    val to: Position,
    val cause: TeleportCause,
) : CancelableEvent

/**
 * [protagonist] went to another world, by a teleport or by a respawn. Denying a teleport keeps them where they are. A respawn
 * cannot be stopped, so denying one respawns them at the spawn of the world they were in.
 */
@TypewriterType(id = CHANGE_WORLD_TYPE_ID)
@TypewriterDisplay(
    name = "On world change",
    description = "A player teleports or respawns in another world.",
    icon = "mdi:earth-arrow-right",
    color = Color.Hex.YELLOW,
)
data class ChangeWorld(
    val protagonist: Protagonist,
    val from: Position,
    val to: Position,
) : CancelableEvent

/** Why a player respawns: they died, they left the End through its portal, or a plugin made them. */
@TypewriterType(id = RESPAWN_REASON_TYPE_ID)
enum class RespawnReason { Death, EndPortal, Plugin }

/** What decides where a player respawns: their bed, their respawn anchor, or the spawn of the world. */
@TypewriterType(id = RESPAWN_PLACE_TYPE_ID)
enum class RespawnPlace { Bed, Anchor, WorldSpawn }

/** [protagonist] respawns for [reason] at [to], which their [place] gave, after they were at [from]. */
@TypewriterType(id = PLAYER_RESPAWN_TYPE_ID)
@TypewriterDisplay(
    name = "On respawn",
    description = "A player respawns. You can check where they appear and why.",
    icon = "material-symbols:refresh-rounded",
    color = Color.Hex.YELLOW,
)
data class PlayerRespawn(
    val protagonist: Protagonist,
    val from: Position,
    val to: Position,
    val reason: RespawnReason,
    val place: RespawnPlace,
) : Event

const val PLAYER_MOVE_TYPE_ID = "459f0d4ab480402e9ccdb639125272d0"
const val TELEPORT_CAUSE_TYPE_ID = "2da909dbb6be44e4a089619099c5bde9"
const val TELEPORT_TYPE_ID = "addf8d2d8be64e49af97d152a334082f"
const val CHANGE_WORLD_TYPE_ID = "70beb7ce773940cb9c019b3dae0ffcd4"
const val RESPAWN_REASON_TYPE_ID = "7f3dc4f195304742ad4b10474e8e3b7b"
const val RESPAWN_PLACE_TYPE_ID = "9b2488159a694016957b71c25ffc5bdb"
const val PLAYER_RESPAWN_TYPE_ID = "2cfb7af045214fb78e618572cc6c12ae"
