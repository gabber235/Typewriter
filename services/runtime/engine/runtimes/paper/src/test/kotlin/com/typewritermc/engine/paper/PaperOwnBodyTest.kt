package com.typewritermc.engine.paper

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import org.bukkit.GameMode
import org.bukkit.entity.Player
import org.bukkit.event.player.PlayerGameModeChangeEvent
import org.bukkit.persistence.PersistentDataContainer
import java.lang.reflect.Proxy

/** A player on a server where nothing but Typewriter listens to a change of game mode. */
private class Playing(
    var mode: GameMode,
) {
    private val kept = mutableMapOf<Any?, Any?>()
    private val data =
        standIn<PersistentDataContainer> { method, arguments ->
            when (method) {
                "get" -> kept[arguments[0]]
                "set" -> null.also { kept[arguments[0]] = arguments[2] }
                "remove" -> null.also { kept -= arguments[0] }
                else -> throw UnsupportedOperationException("This player answers no $method")
            }
        }
    val player: Player =
        standIn { method, arguments ->
            when (method) {
                "getPersistentDataContainer" -> data
                "getGameMode" -> mode
                "setGameMode" -> null.also { change(arguments[0] as GameMode) }
                "getName" -> "alex"
                else -> throw UnsupportedOperationException("This player answers no $method")
            }
        }

    /** What the server does when Typewriter, a command or another plugin gives the player a mode. */
    fun change(to: GameMode) {
        if (to == mode) return
        val event = PlayerGameModeChangeEvent(player, to, PlayerGameModeChangeEvent.Cause.UNKNOWN, null).also { it.keepLent() }
        if (!event.isCancelled) mode = to
    }

    private inline fun <reified T> standIn(crossinline answer: (method: String, arguments: Array<out Any?>) -> Any?): T =
        Proxy.newProxyInstance(T::class.java.classLoader, arrayOf(T::class.java)) { _, method, arguments ->
            answer(method.name, arguments ?: emptyArray())
        } as T
}

/** A player gets their own game mode back. */
val PaperOwnBodyTest by testSuite {
    test("after several lent game modes a player has the one from before the first") {
        val alex = Playing(GameMode.SURVIVAL)

        alex.player.lendGameMode(GameMode.ADVENTURE)
        alex.player.lendGameMode(GameMode.SPECTATOR)
        alex.mode shouldBe GameMode.SPECTATOR
        alex.player.ownGameMode shouldBe GameMode.SURVIVAL

        alex.player.giveBackGameMode()
        alex.mode shouldBe GameMode.SURVIVAL
        alex.change(GameMode.CREATIVE)
        alex.mode shouldBe GameMode.CREATIVE
    }

    test("a game mode something else gives meanwhile waits, and is the one the player gets back") {
        val alex = Playing(GameMode.SURVIVAL)

        alex.player.lendGameMode(GameMode.ADVENTURE)
        alex.change(GameMode.CREATIVE)
        alex.mode shouldBe GameMode.ADVENTURE
        alex.player.ownGameMode shouldBe GameMode.CREATIVE

        alex.player.giveBackGameMode()
        alex.mode shouldBe GameMode.CREATIVE
    }

    test("giving back changes nothing for a player who was lent nothing") {
        val alex = Playing(GameMode.CREATIVE)

        alex.player.giveBackGameMode()

        alex.mode shouldBe GameMode.CREATIVE
    }
}
