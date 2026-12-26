package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.player.ActionResult
import com.typewritermc.engine.minecraft.player.HasPotionEffects
import com.typewritermc.engine.minecraft.player.PotionEffect
import com.typewritermc.engine.minecraft.player.problem
import io.papermc.paper.registry.RegistryAccess
import io.papermc.paper.registry.RegistryKey
import org.bukkit.NamespacedKey
import org.bukkit.entity.Player
import org.bukkit.plugin.Plugin
import org.bukkit.potion.PotionEffect as BukkitPotionEffect
import org.bukkit.potion.PotionEffectType as BukkitPotionEffectType

/** Changes the potion effects of [player] on the server's main thread, whichever thread asks. */
internal class PaperPotionEffects(
    private val player: Player,
    private val plugin: Plugin,
) : HasPotionEffects {
    override suspend fun addEffect(effect: PotionEffect): ActionResult =
        change(effect.type) { type ->
            effect.problem()?.let { return@change ActionResult.Refused(it) }
            val asked = BukkitPotionEffect(type, effect.ticks, effect.amplifier, effect.ambient, effect.particles, effect.icon)
            val had = player.getPotionEffect(type)
            // Minecraft would keep the weaker one hidden behind the stronger, so this is asked before anything changes.
            if (had != null && had.amplifier > asked.amplifier) {
                return@change ActionResult.Refused("You already have a stronger effect of that kind.")
            }
            // Paper answers false when a plugin cancelled it, and also when there was nothing to change.
            val covered =
                had != null && had.amplifier == asked.amplifier && !had.isShorterThan(asked) && !had.look.changesTo(asked.look)
            if (player.addPotionEffect(asked) || covered) ActionResult.Done else ActionResult.Refused("Something stopped the effect.")
        }

    override suspend fun removeEffect(type: PotionEffectType): ActionResult =
        change(type) { known ->
            player.removePotionEffect(known)
            // Paper does not say that a plugin cancelled it.
            if (player.hasPotionEffect(known)) ActionResult.Refused("Something kept the effect.") else ActionResult.Done
        }

    private suspend fun change(
        type: PotionEffectType,
        block: (BukkitPotionEffectType) -> ActionResult,
    ): ActionResult =
        plugin.onMainThread {
            player.unable() ?: type.onThisServer()?.let(block) ?: ActionResult.Refused("This server does not have that effect.")
        }
}

private fun PotionEffectType.onThisServer(): BukkitPotionEffectType? =
    NamespacedKey.fromString(key)?.let { RegistryAccess.registryAccess().getRegistry(RegistryKey.MOB_EFFECT).get(it) }

/** How an effect shows, which Minecraft also changes when the player already has the effect itself. */
internal data class EffectLook(
    val ambient: Boolean,
    val particles: Boolean,
    val icon: Boolean,
) {
    /** Whether Minecraft changes this look when [asked] is added at the same level. It never makes one ambient by that. */
    fun changesTo(asked: EffectLook): Boolean = particles != asked.particles || icon != asked.icon || (ambient && !asked.ambient)
}

private val BukkitPotionEffect.look: EffectLook get() = EffectLook(isAmbient, hasParticles(), hasIcon())

/** How long this lasts in ticks, a started tick included, as Paper counts it. */
internal val PotionEffect.ticks: Int get() = duration?.wholeTicks ?: BukkitPotionEffect.INFINITE_DURATION

/** Paper counts levels from zero. */
internal val PotionEffect.amplifier: Int get() = level - 1
