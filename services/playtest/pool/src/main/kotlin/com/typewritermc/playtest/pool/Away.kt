package com.typewritermc.playtest.pool

import skirout.harness.v1.test_run.LossCause

/**
 * A player its attempt sent away from Paper as a person quits, from its quit until its client is ready
 * on Paper again. It stays on the attempt's lease and is no lost client meanwhile.
 */
internal sealed interface Away {
    /**
     * Its client leaves; Paper seeing it leave answers the session's quit [request]. Without a request
     * the attempt ended meanwhile, and the player comes back to Paper once it left.
     */
    data class Leaving(
        val request: Long?,
    ) : Away

    /** It is off Paper until its attempt asks it back. */
    data object Gone : Away

    /** Its client joins Paper again; Paper taking it back answers the session's rejoin [request]. */
    data class Joining(
        val request: Long,
    ) : Away

    /** What Paper seeing the player leave means. */
    sealed interface Left {
        /** Paper saw it leave as it quit: the quit [request] is answered. */
        data class QuitDone(
            val request: Long,
        ) : Left

        /** Paper saw it leave after its attempt ended: it comes back to Paper. */
        data object ComeBack : Left

        /** It left Paper on no quit of its attempt: its client is lost for [cause]. */
        data class Lost(
            val cause: LossCause,
        ) : Left
    }
}

/**
 * What Paper seeing a player leave for [reason] means, for a player its attempt sent away as this says,
 * or, when null, one that plays as usual. A leave on no quit loses the client: Paper sees a crashed
 * client's connection drop, and times out a frozen one that answers none of its keep alives.
 */
internal fun Away?.left(reason: String): Away.Left =
    when (this) {
        is Away.Leaving -> request?.let { Away.Left.QuitDone(it) } ?: Away.Left.ComeBack
        else -> Away.Left.Lost(LossCause.LeftPaperWrapper(reason.lowercase()))
    }
