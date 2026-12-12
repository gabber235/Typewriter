package com.typewritermc.playtest.pool

import skirout.harness.v1.wire.PlayerClaim

/** Why a player sits out of every claim. */
internal enum class Out {
    /** Its client is lost and the new one is not ready yet. */
    LOST_CLIENT,

    /** It quit for its attempt and its client is not back on Paper yet. */
    AWAY,
}

/**
 * Which of the pool's [players] the next attempt gets. The pool runs one attempt at a time, so an attempt
 * that claims n players gets the pool's first n, once none of them sits out. A player sits out while
 * something holds it [out][holdOut].
 */
internal class Claims<P>(
    private val players: List<P>,
) {
    private val out = mutableMapOf<P, MutableSet<Out>>()

    /** How many players [claimed] takes of this pool; throws when the pool could never serve it. */
    fun count(claimed: PlayerClaim): Int {
        val count =
            when (claimed) {
                is PlayerClaim.CountWrapper -> claimed.value
                PlayerClaim.WHOLE_POOL -> players.size
                else -> throw IllegalArgumentException("a requirement claims players in a way this pool does not know: ${claimed.kind}")
            }
        require(count >= 1) { "a requirement claims at least 1 player, not $count" }
        require(count <= players.size) { "a requirement claims $count players, but the pool holds ${players.size}" }
        return count
    }

    /** The pool's first [count] players, once none of them sits out; null while one does. */
    fun take(count: Int): List<P>? = players.take(count).takeIf { taken -> taken.none(::isOut) }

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
}
