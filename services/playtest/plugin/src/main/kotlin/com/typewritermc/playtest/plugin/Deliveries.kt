package com.typewritermc.playtest.plugin

import java.util.UUID

/**
 * What Paper still has to send players before a probe, claim or resume of theirs is done, so the next
 * stimulus finds its effect sent. A delivery is done at the end of the first tick after it began in which
 * [nothingLeftToSend] holds for each of its players, and its answer is queued on the main thread with
 * [queueOnMain], behind every task queued before, so it follows every packet those tasks send. A player
 * who left holds back no delivery. Main thread only.
 */
internal class Deliveries(
    private val nothingLeftToSend: (UUID) -> Boolean,
    private val queueOnMain: (Runnable) -> Unit,
) {
    private class Delivery(
        players: Collection<UUID>,
        val done: Runnable,
    ) {
        val waiting = players.toMutableSet()
    }

    private val open = mutableListOf<Delivery>()

    /** [done] runs once Paper sent [players] all it holds for them. */
    fun deliver(
        players: Collection<UUID>,
        done: Runnable,
    ) {
        open += Delivery(players, done)
    }

    /** A tick ended: every delivery whose players have nothing left to send is done. */
    fun tickEnded() {
        val iterator = open.iterator()
        while (iterator.hasNext()) {
            val delivery = iterator.next()
            delivery.waiting.removeIf(nothingLeftToSend)
            if (delivery.waiting.isNotEmpty()) continue
            iterator.remove()
            queueOnMain(delivery.done)
        }
    }

    /** [player] left Paper, so nothing more reaches it. */
    fun lose(player: UUID) {
        open.forEach { it.waiting -= player }
    }
}
