package com.typewritermc.engine.delivery

import kotlinx.coroutines.CompletableDeferred

/**
 * Turns per lane, in the order [enter] was called. Other lanes never wait for them. The lane itself keeps the order, so
 * a turn given up before it came lets nobody pass the turns ahead of it.
 */
class Lanes {
    private val lanes = HashMap<Any, LinkedHashSet<Turn>>()

    /** Takes the next turn on [lane]. Whoever takes it must [leave][Turn.leave] it, also when it is cancelled. */
    @Synchronized
    fun enter(lane: Any): Turn {
        val turns = lanes.getOrPut(lane) { linkedSetOf() }
        return Turn(lane).also { turn ->
            turns += turn
            if (turns.size == 1) turn.come.complete(Unit)
        }
    }

    /** Takes [turn] off its lane and returns the turn that comes because of it. */
    @Synchronized
    private fun next(turn: Turn): Turn? {
        val turns = lanes[turn.lane] ?: return null
        val wasFirst = turns.firstOrNull() === turn
        if (!turns.remove(turn) || !wasFirst) return null
        if (turns.isEmpty()) lanes.remove(turn.lane)
        return turns.firstOrNull()
    }

    inner class Turn internal constructor(
        internal val lane: Any,
    ) : AutoCloseable {
        internal val come = CompletableDeferred<Unit>()

        /** Waits until every earlier turn on the lane left. */
        suspend fun await() = come.await()

        /** Gives up the turn, whether it came or not. Leaving again changes nothing. */
        fun leave() {
            // Outside the lock, as the next one may go on at once on this thread.
            next(this)?.come?.complete(Unit)
        }

        override fun close() = leave()
    }
}
