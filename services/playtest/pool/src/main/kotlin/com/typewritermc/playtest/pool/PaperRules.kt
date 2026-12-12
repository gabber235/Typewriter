package com.typewritermc.playtest.pool

import skirout.harness.v1.test_run.LossCause
import skirout.harness.v1.wire.Region

/**
 * The life of the Paper the pool runs ([SharedPaper]), as the rules the pool follows: what it does next
 * at each thing it hears about that Paper. The pool forwards every event to the rules and does what they
 * answer, so the rules hold no connection or process and a unit test drives them alone.
 */
internal interface PaperRules {
    /** How long the Paper may take, from its start until it serves attempts, readiness included. */
    val bootSeconds: Long

    /** An attempt of the pool is [attempt] on this Paper from now on: the region it gets, and what follows. */
    fun claim(attempt: Long): Claiming

    /** The Paper's plugin connected to the pool: Paper is done starting, though not ready yet. */
    fun connected(): List<Do>

    /**
     * The Paper is ready to serve attempts: what its plugins bring up is up, such as Typewriter's first
     * rollout, and no counted work is open. Only from then on may players join it.
     */
    fun paperReady(): List<Do>

    /** The Paper was not ready within its readiness limit; [cause] names what it still waited for. */
    fun paperNotReady(cause: String): List<Do>

    /** The Paper's pool connection closed. */
    fun closed(): List<Do>

    /** [player]'s client is in this Paper's world. */
    fun joined(player: String): List<Do>

    /** [player]'s client steps with this Paper. */
    fun ready(player: String): List<Do>

    /** [player]'s client comes to this Paper anew: it joins and steps again before it counts. */
    fun arriving(player: String): List<Do>

    /** [player]'s client lost this Paper for [reason] without being told to leave. */
    fun dropped(
        player: String,
        reason: String,
    ): List<Do>

    /** Paper could not do what an attempt needs (it could not claim or resume), as [cause] says. */
    fun failed(cause: String): List<Do>

    /** The Paper process ended with [code]. */
    fun exited(code: Int): List<Do>

    /** The Paper's boot limit ran out. */
    fun bootTimedOut(): List<Do>

    /** Where a claimed attempt stands on its Paper, and what the pool does next. */
    data class Claiming(
        val region: Region,
        val todo: List<Do>,
    )

    /** What the pool does next for the Paper, by what it touches. */
    sealed interface Do {
        /** A message to the Paper. */
        sealed interface ToPaper : Do

        /** The players' clients and claims. */
        sealed interface ToPlayers : Do

        /** The pool's game as a whole. */
        sealed interface ToGame : Do

        /** Paper hears the regions the next claims on it get, so it loads their ground ahead. */
        data class RegionsAhead(
            val regions: List<Region>,
        ) : ToPaper

        /** Tells each client to join the Paper. */
        data object Connect : ToPlayers

        /** Paper runs a tick only when its step policy grants it, from now on. */
        data object Step : ToPaper

        /** Paper claims [attempt]'s players: wiped, in its region, then leased. */
        data class Claim(
            val attempt: Long,
        ) : ToPaper

        /** [player] serves claims again. */
        data class Free(
            val player: String,
        ) : ToPlayers

        /** Every client stepped with the Paper once: the game booted, and the pool lends players. */
        data object Booted : ToGame

        /** [player]'s client dropped off the Paper without being told to leave, for [cause]: it is lost, its attempt fails and a new client starts. */
        data class Lose(
            val player: String,
            val cause: String,
        ) : ToPlayers

        /**
         * The game cannot go on for [cause], which the run file lists as the Paper's [loss]: every session
         * hears why and the game stops. Before the game booted it could not run; after, the loss stopped it.
         */
        data class Fail(
            val cause: String,
            val loss: LossCause,
        ) : ToGame
    }
}
