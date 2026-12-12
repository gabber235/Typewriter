package com.typewritermc.playtest.wire

import skirout.harness.v1.wire.Watch

/**
 * The payload Paper sends the client on the game connection itself, beside the game's own packets, so it
 * keeps its order with them. It has its channel, and its body is the Skir binary form of the payload;
 * Paper and the client write and read a body only through here.
 */
object Payload {
    /** The channel of [Watch], from Paper to the client. */
    const val WATCH_CHANNEL = "playtest:watch"

    @JvmStatic
    fun body(watch: Watch): ByteArray = Watch.serializer.toBytes(watch).toByteArray()

    /** Reads the whole of [body]: a body that ends early, carries more or holds no watch is refused. */
    @JvmStatic
    @Throws(WireException::class)
    fun watch(body: ByteArray): Watch = Wire.decode(Watch.serializer, body)
}
