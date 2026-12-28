package com.typewritermc.testing.gamebridge

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.paper.PaperEvents
import com.typewritermc.events.EnginePart
import org.bukkit.Location
import org.bukkit.Material
import org.bukkit.event.entity.EntityPotionEffectEvent
import org.bukkit.event.entity.EntityRegainHealthEvent
import org.bukkit.event.player.PlayerTeleportEvent
import org.bukkit.event.player.PlayerVelocityEvent

/**
 * Stands in for a plugin that protects land: nobody can teleport onto obsidian, nothing pushes a player who stands on
 * crying obsidian, no plugin gives a potion effect to one on gilded blackstone, and nobody on netherrack regains health.
 * A game requirement lays such a block where it wants Paper to stop an action.
 */
class ProtectedGround(
    private val paper: PaperEvents,
) : EnginePart,
    RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        scope.own(
            paper.listen(PlayerTeleportEvent::class) { teleport ->
                if (teleport.to.ground == Material.OBSIDIAN) teleport.isCancelled = true
            },
        )
        scope.own(
            paper.listen(PlayerVelocityEvent::class) { push ->
                if (push.player.location.ground == Material.CRYING_OBSIDIAN) push.isCancelled = true
            },
        )
        scope.own(
            paper.listen(EntityPotionEffectEvent::class) { change ->
                val given = change.cause == EntityPotionEffectEvent.Cause.PLUGIN && change.newEffect != null
                if (given && change.entity.location.ground == Material.GILDED_BLACKSTONE) change.isCancelled = true
            },
        )
        scope.own(
            paper.listen(EntityRegainHealthEvent::class) { healing ->
                if (healing.entity.location.ground == Material.NETHERRACK) healing.isCancelled = true
            },
        )
    }
}

private val Location.ground: Material get() = clone().subtract(0.0, 1.0, 0.0).block.type
