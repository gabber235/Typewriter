package com.typewritermc.playtest.plugin

import com.typewritermc.playtest.wire.Payload
import net.minecraft.network.protocol.common.ClientboundCustomPayloadPacket
import net.minecraft.network.protocol.common.custom.DiscardedPayload
import net.minecraft.resources.Identifier
import org.bukkit.craftbukkit.entity.CraftPlayer
import org.bukkit.entity.Player
import skirout.harness.v1.wire.OnGameConnection

private val CHANNEL: Identifier = Identifier.parse(Payload.CHANNEL)

/**
 * Sends [player]'s client [message] on its game connection, in order with every packet Paper sent it
 * before, as a raw payload, since Bukkit's plugin messages drop channels the client never announced.
 */
internal fun sendInOrder(
    player: Player,
    message: OnGameConnection,
) {
    (player as CraftPlayer).handle.connection.send(ClientboundCustomPayloadPacket(DiscardedPayload(CHANNEL, Payload.body(message))))
}
