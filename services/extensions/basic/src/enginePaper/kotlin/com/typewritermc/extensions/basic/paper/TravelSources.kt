package com.typewritermc.extensions.basic.paper

import com.typewritermc.engine.minecraft.block.BlockState
import com.typewritermc.engine.paper.PaperEventPolicy
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.engine.paper.position
import com.typewritermc.engine.paper.protagonist
import com.typewritermc.engine.paper.typed
import com.typewritermc.events.Source
import com.typewritermc.extensions.basic.events.ChangeWorld
import com.typewritermc.extensions.basic.events.PlayerMove
import com.typewritermc.extensions.basic.events.PlayerRespawn
import com.typewritermc.extensions.basic.events.RespawnPlace
import com.typewritermc.extensions.basic.events.RespawnReason
import com.typewritermc.extensions.basic.events.Teleport
import com.typewritermc.extensions.basic.events.TeleportCause
import org.bukkit.Location
import org.bukkit.event.EventPriority
import org.bukkit.event.player.PlayerMoveEvent
import org.bukkit.event.player.PlayerRespawnEvent
import org.bukkit.event.player.PlayerTeleportEvent
import org.bukkit.event.player.PlayerRespawnEvent.RespawnReason as PaperRespawnReason
import org.bukkit.event.player.PlayerTeleportEvent.TeleportCause as PaperTeleportCause

/** Reports every move that changes where a player is; a denied one puts them back. */
class PlayerMoveSource(
    paper: PaperEvents,
) : Source<PlayerMove, Unit> by paper.playerSource(
        PlayerMoveEvent::class,
        PlayerMove::class,
        convert = {
            if (hasChangedPosition()) PlayerMove(player.protagonist, from.position, to.position, to.ground) else null
        },
    )

/** Reports every teleport that no [ChangeWorld] denied, since that one decides first. */
class TeleportSource(
    paper: PaperEvents,
) : Source<Teleport, Unit> by paper.playerSource(
        PlayerTeleportEvent::class,
        Teleport::class,
        policy = PaperEventPolicy(priority = EventPriority.HIGH),
        convert = { Teleport(player.protagonist, from.position, to.position, cause.typed) },
    )

/** Reports the teleports to another world. */
class ChangeWorldByTeleportSource(
    paper: PaperEvents,
) : Source<ChangeWorld, Unit> by paper.playerSource(
        PlayerTeleportEvent::class,
        ChangeWorld::class,
        convert = { if (from.world == to.world) null else ChangeWorld(player.protagonist, from.position, to.position) },
    )

/** Reports the respawns in another world. Paper cannot cancel a respawn, so a denied one happens in the player's own world. */
class ChangeWorldByRespawnSource(
    paper: PaperEvents,
) : Source<ChangeWorld, Unit> by paper.playerSource(
        PlayerRespawnEvent::class,
        ChangeWorld::class,
        policy = PaperEventPolicy(deny = { setRespawnLocation(player.world.spawnLocation) }),
        convert = {
            if (player.world == respawnLocation.world) {
                null
            } else {
                ChangeWorld(player.protagonist, player.location.position, respawnLocation.position)
            }
        },
    )

/** Reports every respawn where it ends up, after every plugin and every denied [ChangeWorld] had its say. */
class PlayerRespawnSource(
    paper: PaperEvents,
) : Source<PlayerRespawn, Unit> by paper.playerSource(
        PlayerRespawnEvent::class,
        PlayerRespawn::class,
        policy = PaperEventPolicy(priority = EventPriority.MONITOR),
        convert = {
            PlayerRespawn(
                protagonist = player.protagonist,
                from = player.location.position,
                to = respawnLocation.position,
                reason = respawnReason.typed,
                place =
                    when {
                        isBedSpawn -> RespawnPlace.Bed
                        isAnchorSpawn -> RespawnPlace.Anchor
                        else -> RespawnPlace.WorldSpawn
                    },
            )
        },
    )

/** Less than the thinnest block is high, so somebody on a carpet stands on the carpet. */
private const val UNDER_FEET = 0.01

/** The block right under somebody who stands here, or null when asking would load the world. */
private val Location.ground: BlockState?
    get() =
        clone()
            .subtract(0.0, UNDER_FEET, 0.0)
            .takeIf(Location::isChunkLoaded)
            ?.block
            ?.blockData
            ?.typed

private val PaperRespawnReason.typed: RespawnReason
    get() =
        when (this) {
            PaperRespawnReason.DEATH -> RespawnReason.Death
            PaperRespawnReason.END_PORTAL -> RespawnReason.EndPortal
            PaperRespawnReason.PLUGIN -> RespawnReason.Plugin
        }

/** By name, since releases of Paper renamed and added causes. */
private val PaperTeleportCause.typed: TeleportCause
    get() =
        when (name) {
            "ENDER_PEARL" -> TeleportCause.EnderPearl
            "COMMAND" -> TeleportCause.Command
            "PLUGIN" -> TeleportCause.Plugin
            "NETHER_PORTAL" -> TeleportCause.NetherPortal
            "END_PORTAL" -> TeleportCause.EndPortal
            "END_GATEWAY" -> TeleportCause.EndGateway
            "SPECTATE" -> TeleportCause.Spectate
            "CONSUMABLE_EFFECT", "CHORUS_FRUIT" -> TeleportCause.Consumable
            "DISMOUNT" -> TeleportCause.Dismount
            "EXIT_BED" -> TeleportCause.ExitBed
            else -> TeleportCause.Other
        }
