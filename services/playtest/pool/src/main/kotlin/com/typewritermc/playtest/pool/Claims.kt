package com.typewritermc.playtest.pool

import skirout.harness.v1.wire.PlayerClaim

/** Why a player sits out of every claim. */
internal enum class Out {
    /** Its client is lost and the new one is not ready yet. */
    LOST_CLIENT,

    /** Work that hung on it still runs. */
    HUNG_WORK,

    /** It quit for its attempt and its client is not back on Paper yet. */
    AWAY,
}

/**
 * Submission [submission] waits for the [players] it claims, a count or the whole pool; Paper grants its
 * ticks no sooner than [pace] milliseconds apart.
 */
internal data class Claim(
    val submission: Long,
    val players: PlayerClaim,
    val pace: Int = 0,
)

/** [players] go to [session]'s [submission] until its attempt ends. */
internal data class Grant<S, P>(
    val session: S,
    val submission: Long,
    val players: List<P>,
)

/**
 * Which waiting attempt gets which of the pool's [players]. Each attempt claims 1 to all of them and
 * gets them together; attempts submitted together, side by side, all get theirs at the same moment.
 * Sessions (test JVMs) take turns, so one that arrives late is served next instead of behind everything
 * queued before it. The claim whose turn it is holds back every later claim until enough players are
 * free for it, so a group is never starved by smaller claims. A player is free once no attempt holds it
 * and nothing holds it [out][holdOut].
 *
 * Paper runs the attempts of one pace at a time, so no attempt paces another's windows: a claim at
 * Paper's current pace goes before any at another, in turn order, and the pace switches to the next
 * claim's, turn order again, once no attempt runs on Paper and no claim waits at its pace.
 */
internal class Claims<S, P>(
    private val players: List<P>,
) {
    /** Submissions that wait together, each for its [counts] of players. */
    private class Waiting(
        val together: List<Claim>,
        val counts: List<Int>,
    ) {
        val count = counts.sum()

        /** The pace its attempts run at. */
        val pace = together.first().pace

        /** Whether it may run while Paper runs at [pace]. */
        fun runsAt(pace: Int) = this.pace == pace
    }

    /** A session's waiting claims in submission order, and when it was last served. */
    private class Turn(
        val arrived: Long,
    ) {
        val waiting = ArrayDeque<Waiting>()
        var served = Long.MIN_VALUE
    }

    private val turns = mutableMapOf<S, Turn>()
    private val claimed = mutableSetOf<P>()

    /** The players attempts hold, and the pace Paper runs at. */
    private val onPaper = mutableSetOf<P>()
    private var pace = 0
    private val out = mutableMapOf<P, MutableSet<Out>>()
    private var clock = 0L

    /** [session]'s claims in [together], each waiting for its players, all granted at the same moment. */
    fun submit(
        session: S,
        vararg together: Claim,
    ) {
        require(together.isNotEmpty()) { "a submission names at least 1 attempt" }
        val counts = together.map { countOf(it.players) }
        for (count in counts) require(count >= 1) { "a requirement claims at least 1 player, not $count" }
        val count = counts.sum()
        require(count <= players.size) { "a requirement claims $count players, but the pool holds ${players.size}" }
        turns.getOrPut(session) { Turn(clock++) }.waiting.addLast(Waiting(together.toList(), counts))
    }

    /** How many players [claimed] takes of this pool. */
    private fun countOf(claimed: PlayerClaim): Int =
        when (claimed) {
            is PlayerClaim.CountWrapper -> claimed.value
            PlayerClaim.WHOLE_POOL -> players.size
            else -> throw IllegalArgumentException("a requirement claims players in a way this pool does not know: ${claimed.kind}")
        }

    /** The attempt holding [released] ended; they are free for the next claim unless something holds them out. */
    fun release(released: List<P>) {
        claimed -= released.toSet()
        onPaper -= released.toSet()
    }

    /** [player] sits out of every claim for [why] until [letBack] for it; an attempt holding it keeps it. */
    fun holdOut(
        player: P,
        why: Out,
    ) {
        out.getOrPut(player) { mutableSetOf() } += why
    }

    /** [player] no longer sits out for [why]. */
    fun letBack(
        player: P,
        why: Out,
    ) {
        val reasons = out[player] ?: return
        reasons -= why
        if (reasons.isEmpty()) out -= player
    }

    /** Whether something holds [player] out of every claim. */
    fun isOut(player: P): Boolean = player in out

    /** [session] is gone, and so are its waiting claims. */
    fun leave(session: S) {
        turns.remove(session)
    }

    /**
     * Grants every claim that can run now, in turn order: the session served longest ago goes first, and
     * a session never served before every served one. A claim at Paper's current pace goes before any at
     * another. Stops at the first claim that does not fit.
     */
    fun grants(): List<Grant<S, P>> {
        val granted = mutableListOf<Grant<S, P>>()
        while (true) {
            val (session, turn, head) = next() ?: break
            val free = players.filter { it !in claimed && it !in out }
            if (head.count > free.size) break
            pace = head.pace
            var next = 0
            for ((claim, count) in head.together.zip(head.counts)) {
                val taken = free.subList(next, next + count)
                next += count
                claimed += taken
                onPaper += taken
                granted += Grant(session, claim.submission, taken.toList())
            }
            turn.waiting.remove(head)
            turn.served = clock++
        }
        return granted
    }

    /**
     * The claim whose turn it is: in turn order, the first that runs at Paper's pace, or, once no attempt
     * runs on Paper, the first in line, at whatever pace.
     */
    private fun next(): Triple<S, Turn, Waiting>? {
        val inTurn =
            turns.entries
                .filter { it.value.waiting.isNotEmpty() }
                .sortedWith(compareBy({ it.value.served }, { it.value.arrived }))
        return inTurn.firstNotNullOfOrNull { (session, turn) ->
            turn.waiting.firstOrNull { it.runsAt(pace) }?.let { Triple(session, turn, it) }
        } ?: inTurn.firstOrNull()?.takeIf { onPaper.isEmpty() }?.let { (session, turn) -> Triple(session, turn, turn.waiting.first()) }
    }
}
