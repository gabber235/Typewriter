package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.player.ServerName
import com.typewritermc.engine.minecraft.player.SwitchResult
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.bukkit.Server
import org.bukkit.entity.Player
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.messaging.StandardMessenger
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.lang.reflect.Proxy
import java.util.UUID

/**
 * A connection to a player through a proxy that [answer]s each message, over the messenger Paper itself uses. The
 * messenger refuses what a real one refuses, such as a message on a channel nobody registered.
 */
private class ProxiedConnection(
    var connected: Boolean = true,
    private val answer: ProxiedConnection.(List<String>) -> Unit,
) {
    val messenger = StandardMessenger()

    /** What the proxy was sent, each message as its texts. */
    val sent = mutableListOf<List<String>>()
    private val uuid = UUID.fromString("8667ba71-b85a-4004-af54-457a9734eed7")
    private val server: Server = answering { method, _ -> mapOf("getMessenger" to messenger, "isPrimaryThread" to true)[method] }
    val plugin: Plugin = answering { method, _ -> mapOf("getServer" to server, "isEnabled" to true)[method] }
    val player: Player =
        answering { method, arguments ->
            when (method) {
                "getUniqueId" -> uuid
                "isConnected" -> connected
                "sendPluginMessage" -> receive(arguments[1] as String, arguments[2] as ByteArray)
                else -> null
            }
        }

    fun reply(vararg texts: String) {
        val bytes = ByteArrayOutputStream()
        DataOutputStream(bytes).use { out -> texts.forEach(out::writeUTF) }
        reply(bytes.toByteArray())
    }

    fun reply(bytes: ByteArray) = messenger.dispatchIncomingMessage(player, WIRE_CHANNEL, bytes)

    private fun receive(
        channel: String,
        message: ByteArray,
    ) {
        StandardMessenger.validatePluginMessage(messenger, plugin, channel, message)
        // The name a player's connection sends it under, which is the only one a proxy answers.
        StandardMessenger.validateAndCorrectChannel(channel) shouldBe WIRE_CHANNEL
        val input = DataInputStream(ByteArrayInputStream(message))
        val texts = buildList { while (input.available() > 0) add(input.readUTF()) }
        sent += texts
        answer(texts)
    }
}

/** A [T] that gives what [answer] gives for each method, and fails a method it gives null for. */
private inline fun <reified T> answering(crossinline answer: (method: String, arguments: Array<out Any?>) -> Any?): T =
    Proxy.newProxyInstance(T::class.java.classLoader, arrayOf(T::class.java)) { proxy, method, arguments ->
        when (method.name) {
            "toString" -> "connection ${T::class.simpleName}"
            "hashCode" -> System.identityHashCode(proxy)
            "equals" -> proxy === arguments.single()
            else -> answer(method.name, arguments.orEmpty()) ?: throw UnsupportedOperationException(method.name)
        }
    } as T

/** What a proxy and a server call the channel between them. */
private const val WIRE_CHANNEL = "bungeecord:main"

private val LIST = listOf("GetServers")

private val GONE_PLAYER = SwitchResult.Refused("The player is not on this server any more.")

val PaperServerSwitchTest by testSuite {
    /** What a switch to [server] came to, after which nothing may still listen for the proxy. */
    suspend fun ProxiedConnection.switchTo(server: String): SwitchResult =
        PaperServerSwitch(player, plugin).switchTo(ServerName(server)).also {
            messenger.getIncomingChannels(plugin).shouldBeEmpty()
        }

    test("a move is requested once the proxy was asked for it, while the player is still here") {
        runTest {
            val connection = ProxiedConnection { if (it == LIST) reply("GetServers", "Lobby, dungeons") }

            connection.switchTo("lobby") shouldBe SwitchResult.Requested

            connection.sent shouldContainExactly listOf(LIST, listOf("Connect", "Lobby"))
            connection.connected shouldBe true
        }
    }

    test("a server the proxy does not have is refused without asking for the move") {
        runTest {
            val connection = ProxiedConnection { reply("GetServers", "lobby, dungeons") }

            connection.switchTo("arena") shouldBe SwitchResult.Refused("There is no server `arena` to go to.")

            connection.sent shouldContainExactly listOf(LIST)
        }
    }

    test("without a proxy the move is refused, whatever else arrives on the channel") {
        runTest {
            val connection =
                ProxiedConnection {
                    reply("PlayerCount", "ALL")
                    reply(byteArrayOf(0, 9, 1))
                }

            connection.switchTo("lobby") shouldBe SwitchResult.Refused("This server cannot send you to another one.")

            connection.sent shouldContainExactly listOf(LIST)
        }
    }

    test("a player who already left is asked nothing about") {
        runTest {
            val connection = ProxiedConnection(connected = false) {}

            connection.switchTo("lobby") shouldBe GONE_PLAYER

            connection.sent.shouldBeEmpty()
        }
    }

    test("a player who leaves while the proxy answers is not moved") {
        runTest {
            val connection =
                ProxiedConnection {
                    connected = false
                    reply("GetServers", "lobby")
                }

            connection.switchTo("lobby") shouldBe GONE_PLAYER

            connection.sent shouldContainExactly listOf(LIST)
        }
    }
}
