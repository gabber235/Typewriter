package com.typewritermc.engine.delivery

import kotlinx.coroutines.CompletableDeferred

/** Turns per lane, in the order [enter] was called. Other lanes never wait for them. */
internal class Lanes {
    private val tails = HashMap<Any, Turn>()

    @Synchronized
    fun enter(lane: Any): Turn = Turn(lane, tails[lane]).also { tails[lane] = it }

    @Synchronized
    private fun left(turn: Turn) {
        tails.remove(turn.lane, turn)
    }

    inner class Turn(
        val lane: Any,
        before: Turn?,
    ) {
        private val earlier = before?.done
        private val done = CompletableDeferred<Unit>()

        /** Waits until every earlier turn on the lane left. */
        suspend fun await() {
            earlier?.await()
        }

        /** Lets the next turn go; leaving again changes nothing. */
        fun leave() {
            if (done.complete(Unit)) left(this)
        }
    }
}
