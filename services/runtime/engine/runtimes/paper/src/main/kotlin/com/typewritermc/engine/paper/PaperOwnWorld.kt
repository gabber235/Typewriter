package com.typewritermc.engine.paper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.minecraft.player.HasOwnWorld
import com.typewritermc.engine.minecraft.player.HasTabList
import com.typewritermc.engine.minecraft.player.Weather
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.paper.text.toComponent
import org.bukkit.NamespacedKey
import org.bukkit.WeatherType
import org.bukkit.attribute.Attribute
import org.bukkit.attribute.AttributeModifier
import org.bukkit.entity.Player
import org.bukkit.plugin.Plugin

/** Makes the world another one for [player], on the server's main thread, whichever thread asks. */
internal class PaperOwnWorld(
    private val player: Player,
    private val plugin: Plugin,
) : HasOwnWorld,
    HasTabList {
    override suspend fun showWeather(weather: Weather?) =
        plugin.onMainThread {
            when (weather) {
                null -> player.resetPlayerWeather()
                Weather.Clear -> player.setPlayerWeather(WeatherType.CLEAR)
                Weather.Rain -> player.setPlayerWeather(WeatherType.DOWNFALL)
            }
        }

    override suspend fun showTime(ticks: Int?) =
        plugin.onMainThread {
            if (ticks == null) player.resetPlayerTime() else player.setPlayerTime(Math.floorMod(ticks, DAY).toLong(), false)
        }

    /** The game does not save this modifier, so the player's own speed was never gone, also after a crash. */
    override suspend fun walkAt(speed: Double?) =
        plugin.onMainThread {
            val walking = player.getAttribute(Attribute.MOVEMENT_SPEED) ?: return@onMainThread
            walking.removeModifier(WALK_SPEED)
            if (speed != null) {
                val difference = speed - walking.baseValue
                walking.addTransientModifier(AttributeModifier(WALK_SPEED, difference, AttributeModifier.Operation.ADD_NUMBER))
            }
        }

    override suspend fun showTabList(
        header: RichText,
        footer: RichText,
    ) = plugin.onMainThread { player.sendPlayerListHeaderAndFooter(header.toComponent(), footer.toComponent()) }

    private companion object {
        const val DAY = 24_000
        val WALK_SPEED = NamespacedKey("typewriter", "walk_speed")
    }
}

/** Gives every player who is online already their own world back, since an engine that ran before this one may have changed it. */
internal class PaperOwnWorlds(
    private val plugin: Plugin,
) : RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        for (player in plugin.onMainThread { plugin.server.onlinePlayers.toList() }) {
            PaperOwnWorld(player, plugin).run {
                showWeather(null)
                showTime(null)
                walkAt(null)
                showTabList(RichText(""), RichText(""))
            }
        }
    }
}
