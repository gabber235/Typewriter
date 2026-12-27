package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.player.CanSwitchServer
import com.typewritermc.engine.minecraft.player.ServerName
import com.typewritermc.engine.minecraft.player.SwitchResult
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull
import org.bukkit.entity.Player
import org.bukkit.plugin.Plugin
import org.bukkit.plugin.messaging.PluginMessageListener
import java.io.ByteArrayOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.io.IOException
import kotlin.time.Duration.Companion.seconds

/** Moves [player] through the proxy in front of this server, over the channel BungeeCord and Velocity both answer. */
internal class PaperServerSwitch(
    private val player: Player,
    private val plugin: Plugin,
) : CanSwitchServer {
    override suspend fun switchTo(server: ServerName): SwitchResult = ProxyMove(player, plugin).use { it.request(server) }
}

/**
 * One move of [player], which listens to the proxy until it closes. The proxy says nothing about a move, and nothing says
 * that there is no proxy. So this first asks which servers there are, which only a proxy answers, and asks for the move
 * when the server is among them. After that nothing here can tell a move that fails from one that takes long.
 */
private class ProxyMove(
    private val player: Player,
    private val plugin: Plugin,
) : PluginMessageListener,
    AutoCloseable {
    private val servers = CompletableDeferred<List<String>>()

    suspend fun request(server: ServerName): SwitchResult {
        val asked =
            whileConnected {
                listen()
                send(LIST_SERVERS)
            }
        if (!asked) return SwitchResult.Refused(GONE.message)
        // The proxy's answer ends the wait on the main thread. No answer is one as well.
        @Suppress("ForbiddenMethodCall/engineWaits")
        val listed =
            withTimeoutOrNull(ANSWERS_WITHIN) { servers.await() }
                ?: return SwitchResult.Refused("This server cannot send you to another one.")
        // A proxy finds a server whatever the case of its name.
        val known =
            listed.firstOrNull { it.equals(server.name, ignoreCase = true) }
                ?: return SwitchResult.Refused("There is no server `${server.name}` to go to.")
        return if (whileConnected { send(CONNECT, known) }) SwitchResult.Requested else SwitchResult.Refused(GONE.message)
    }

    override fun onPluginMessageReceived(
        channel: String,
        player: Player,
        message: ByteArray,
    ) {
        if (player.uniqueId == this.player.uniqueId) serversIn(message)?.let(servers::complete)
    }

    override fun close() {
        // The outgoing channel stays registered: another move of the same plugin can be about to use it.
        plugin.server.messenger.unregisterIncomingPluginChannel(plugin, CHANNEL, this)
    }

    private fun listen() {
        plugin.server.messenger.registerOutgoingPluginChannel(plugin, CHANNEL)
        plugin.server.messenger.registerIncomingPluginChannel(plugin, CHANNEL, this)
    }

    private fun send(vararg texts: String) {
        val message = ByteArrayOutputStream()
        DataOutputStream(message).use { out -> texts.forEach(out::writeUTF) }
        player.sendPluginMessage(plugin, CHANNEL, message.toByteArray())
    }

    /** Runs [block] on the main thread if the player is still here, and says whether they were. */
    private suspend fun whileConnected(block: () -> Unit): Boolean =
        plugin.onMainThread {
            player.isConnected.also { if (it) block() }
        }

    private companion object {
        /**
         * Paper swaps this name with `bungeecord:main`, the one on the wire, each time it looks a channel up. Only a
         * listener registered under this name hears what a proxy sends, and only this name is sent as the one on the wire.
         */
        const val CHANNEL = "BungeeCord"
        const val CONNECT = "Connect"

        /** Long enough for a busy proxy, since a wrong refusal is worse than a late one. */
        val ANSWERS_WITHIN = 3.seconds
    }
}

private const val LIST_SERVERS = "GetServers"

/** The servers a proxy lists in [message], or null when it is about anything else. Without a proxy a client writes it. */
private fun serversIn(message: ByteArray): List<String>? {
    try {
        val input = DataInputStream(message.inputStream())
        return if (input.readUTF() == LIST_SERVERS) input.readUTF().split(',').map(String::trim) else null
    } catch (_: IOException) {
        return null
    }
}
