package com.typewritermc.playtest.wire

import skirout.harness.v1.wire.OnGameConnection

/**
 * What Paper sends the client on the game connection itself, beside the game's own packets, so it keeps
 * its order with them. It has its channel, and its body is the Skir binary form of the message; Paper and
 * the client write and read a body only through here.
 */
object Payload {
    /** The channel of [OnGameConnection], from Paper to the client. */
    const val CHANNEL = "playtest:game"

    @JvmStatic
    fun body(message: OnGameConnection): ByteArray = OnGameConnection.serializer.toBytes(message).toByteArray()

    /** Reads the whole of [body]: a body that ends early, carries more or holds no message is refused. */
    @JvmStatic
    @Throws(WireException::class)
    fun message(body: ByteArray): OnGameConnection = Wire.decode(OnGameConnection.serializer, body)
}
