package com.typewritermc.playtest

import com.typewritermc.playtest.wire.Wire
import skirout.harness.v1.wire.Lease
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.Player
import skirout.harness.v1.wire.Region
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.Socket
import java.nio.file.Path
import java.util.UUID

/**
 * A game pool a test scripts message by message: a stand in pool of [run] in [poolDir] that takes the one session
 * connecting to it, hands the test each message that session sends, and sends the session what the test tells it.
 * [settings] are those of a test JVM of that run, which [PoolSession.open] connects with.
 */
class ScriptedPool(
    poolDir: Path,
    run: String,
) : AutoCloseable {
    private val standIn = standInPool(poolDir, run)
    internal val settings: PlaytestSettings = launcherSettings(poolDir, run)
    private val session: Socket by lazy { standIn.server.accept() }
    private val input by lazy { DataInputStream(BufferedInputStream(session.getInputStream())) }
    private val output by lazy { DataOutputStream(BufferedOutputStream(session.getOutputStream())) }

    /** Waits for the next message the session sends of kind [T], passing over the ones before it. */
    inline fun <reified T : Message> receive(): T {
        while (true) {
            val message = next()
            if (message is T) return message
        }
    }

    /** The next message the session sends, waiting for it. */
    fun next(): Message = Wire.read(input)

    /** Sends the session [message]. */
    fun send(message: Message) = synchronized(output) { Wire.write(output, message) }

    /** Leases the next submission the session sends to [players], each named; returns the submission's id. */
    fun lease(vararg players: String): Long = receive<Message.SubmitWrapper>().value.submission.also { lease(it, *players) }

    /** Leases [submission] to [players], each named. */
    fun lease(
        submission: Long,
        vararg players: String,
    ) {
        send(
            Message.LeaseWrapper(
                Lease(
                    submission = submission,
                    players = players.map { Player(name = it, uuid = UUID.nameUUIDFromBytes(it.toByteArray()).toString()) },
                    region = Region(x = 0, z = 0),
                ),
            ),
        )
    }

    override fun close() {
        standIn.close()
    }
}
