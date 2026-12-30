package com.typewritermc.engine.paper

import com.typewritermc.discovery.RuntimeRegistrar
import com.typewritermc.discovery.RuntimeScope
import com.typewritermc.engine.minecraft.player.CanBeLocked
import com.typewritermc.engine.minecraft.player.GameMode
import com.typewritermc.engine.minecraft.player.HasGameMode
import net.kyori.adventure.text.Component
import org.bukkit.NamespacedKey
import org.bukkit.attribute.Attribute
import org.bukkit.attribute.AttributeModifier
import org.bukkit.entity.Player
import org.bukkit.event.EventPriority
import org.bukkit.event.player.PlayerGameModeChangeEvent
import org.bukkit.event.player.PlayerJoinEvent
import org.bukkit.event.player.PlayerMoveEvent
import org.bukkit.event.player.PlayerQuitEvent
import org.bukkit.persistence.PersistentDataType
import org.bukkit.plugin.Plugin
import org.bukkit.GameMode as PaperGameMode

/**
 * Changes how [player] plays and whether they can walk, on the server's main thread, whichever thread asks.
 *
 * The player's own game mode is kept in the player's own data. The server saves that together with the mode they have, so
 * after a crash the two always belong together.
 */
internal class PaperOwnBody(
    private val player: Player,
    private val plugin: Plugin,
) : HasGameMode,
    CanBeLocked {
    override suspend fun playAs(mode: GameMode?) =
        plugin.onMainThread { if (mode == null) player.giveBackGameMode() else player.lendGameMode(mode.paper) }

    override suspend fun lock(locked: Boolean) = plugin.onMainThread { player.isLocked = locked }
}

/**
 * Keeps what [PaperOwnBody] did to players right while other things happen to them: a game mode something else gives them
 * waits until their own is back, and nothing moves a player who is locked. A player who leaves has their own mode again
 * before the server saves them, and so does one who joins after a crash.
 */
internal class PaperOwnBodies(
    private val plugin: Plugin,
    private val events: PaperEvents,
) : RuntimeRegistrar {
    context(scope: RuntimeScope)
    override suspend fun register() {
        events.listen(PlayerGameModeChangeEvent::class, EventPriority.HIGHEST) { it.keepLent() }
        events.listen(PlayerMoveEvent::class, EventPriority.HIGHEST) { it.keepLocked() }
        events.listen(PlayerJoinEvent::class, EventPriority.LOWEST) { it.player.giveBack() }
        events.listen(PlayerQuitEvent::class, EventPriority.MONITOR) { it.player.giveBack() }
        plugin.onMainThread { plugin.server.onlinePlayers.forEach { it.giveBack() } }
    }

    private fun Player.giveBack() {
        giveBackGameMode()
        isLocked = false
    }
}

/** What [GameMode] is called by Paper. */
internal val GameMode.paper: PaperGameMode
    get() =
        when (this) {
            GameMode.Survival -> PaperGameMode.SURVIVAL
            GameMode.Creative -> PaperGameMode.CREATIVE
            GameMode.Adventure -> PaperGameMode.ADVENTURE
            GameMode.Spectator -> PaperGameMode.SPECTATOR
        }

/** What Paper calls this game mode, as formulas know it. */
val PaperGameMode.typed: GameMode
    get() =
        when (this) {
            PaperGameMode.SURVIVAL -> GameMode.Survival
            PaperGameMode.CREATIVE -> GameMode.Creative
            PaperGameMode.ADVENTURE -> GameMode.Adventure
            PaperGameMode.SPECTATOR -> GameMode.Spectator
        }

private val OWN_GAME_MODE = NamespacedKey("typewriter", "own_game_mode")
private val LENT_GAME_MODE = NamespacedKey("typewriter", "lent_game_mode")

/** The game mode the player gets back, or the one they have when they were lent none. */
internal val Player.ownGameMode: PaperGameMode get() = kept(OWN_GAME_MODE) ?: gameMode

private fun Player.kept(key: NamespacedKey): PaperGameMode? =
    persistentDataContainer.get(key, PersistentDataType.STRING)?.let { name -> PaperGameMode.entries.firstOrNull { it.name == name } }

private fun Player.keep(
    key: NamespacedKey,
    mode: PaperGameMode,
) = persistentDataContainer.set(key, PersistentDataType.STRING, mode.name)

internal fun Player.lendGameMode(mode: PaperGameMode) {
    keep(OWN_GAME_MODE, ownGameMode)
    keep(LENT_GAME_MODE, mode)
    gameMode = mode
}

internal fun Player.giveBackGameMode() {
    val own = kept(OWN_GAME_MODE)
    persistentDataContainer.remove(OWN_GAME_MODE)
    persistentDataContainer.remove(LENT_GAME_MODE)
    if (own != null) gameMode = own
}

/** Something else gives the player a mode while they were lent one, so that is what they get back. */
internal fun PlayerGameModeChangeEvent.keepLent() {
    if (player.kept(OWN_GAME_MODE) == null || player.kept(LENT_GAME_MODE) == newGameMode) return
    player.keep(OWN_GAME_MODE, newGameMode)
    isCancelled = true
    cancelMessage(Component.text("${player.name} gets that game mode as soon as the override on it ends."))
}

private val LOCKED = NamespacedKey("typewriter", "locked")

/** What a player gets from one place to another with. */
private val steps: List<Attribute> get() = listOf(Attribute.MOVEMENT_SPEED, Attribute.JUMP_STRENGTH)

/** The game does not save these modifiers, so nobody stays locked after a crash. */
internal var Player.isLocked: Boolean
    get() = getAttribute(Attribute.MOVEMENT_SPEED)?.getModifier(LOCKED) != null
    set(locked) {
        for (step in steps.mapNotNull(::getAttribute)) {
            step.removeModifier(LOCKED)
            if (locked) step.addTransientModifier(AttributeModifier(LOCKED, -1.0, AttributeModifier.Operation.MULTIPLY_SCALAR_1))
        }
    }

/** Undoes what still moves a locked player, such as a push or flying. They keep looking around, and gravity goes on. */
internal fun PlayerMoveEvent.keepLocked() {
    if (!hasChangedPosition() || !player.isLocked) return
    val falls = to.y < from.y
    if (to.x == from.x && to.z == from.z && falls) return
    to =
        from.clone().apply {
            if (falls) y = this@keepLocked.to.y
            yaw = this@keepLocked.to.yaw
            pitch = this@keepLocked.to.pitch
        }
}
