package com.typewritermc.playtest.pool

import skirout.harness.v1.test_run.LossCause
import skirout.harness.v1.wire.Region

/**
 * The life of the Paper [name], which the client of every one of [players] joins and every attempt runs
 * on, as the rules the pool follows: what it does next at each thing it hears about that Paper. The pool
 * forwards every event here and does what it answers, so this holds no connection or process and a unit
 * test drives it alone.
 *
 * The clients join only once the Paper is ready: every file it awaits exists, such as the one the stack
 * writes once Typewriter's engine on it is active. The game boots once every client was ready on it; from
 * then on each ready client's player serves claims. Each attempt stands in a region no earlier attempt
 * got. A client that drops off it is lost, and anything that ends the Paper ends the game.
 */
internal class PaperLife(
    private val name: String,
    private val players: Set<String>,
) {
    private val regions = Regions(ahead = players.size)
    private val readyPlayers = mutableSetOf<String>()
    private var booted = false
    private var ready = false

    /** An attempt of the pool is [attempt] on this Paper from now on: the region it gets, and what follows. */
    fun claim(attempt: Long): Claiming = Claiming(regions.next(), listOf(Do.Claim(attempt), Do.RegionsAhead(regions.ahead())))

    /** The Paper's plugin connected to the pool: Paper is done starting, though not ready yet. */
    fun connected(): List<Do> = listOf(Do.RegionsAhead(regions.ahead()))

    /** The Paper is ready to serve attempts. Only from now on may players join it. */
    fun paperReady(): List<Do> {
        ready = true
        return listOf(Do.Connect)
    }

    /** Whether a client may join the Paper now: only once it is ready, whenever the client reached the pool. */
    fun mayJoin(): Boolean = ready

    /** The Paper was not ready within its readiness limit; [cause] names what it still awaited. It serves the whole game, so the game ends. */
    fun paperNotReady(cause: String): List<Do> = listOf(Do.Fail("$name was not ready: $cause", LossCause.NEVER_READY))

    /** The Paper's pool connection closed. */
    fun closed(): List<Do> = listOf(Do.Fail("$name closed its pool connection", LossCause.LeftWrapper("it closed its pool connection")))

    /** [player]'s client is in this Paper's world and nothing covers the game. */
    fun ready(player: String): List<Do> {
        readyPlayers += player
        if (booted || !readyPlayers.containsAll(players)) return listOf(Do.Free(player))
        booted = true
        return listOf(Do.Free(player), Do.Booted)
    }

    /** [player]'s client comes to this Paper anew: it is ready again before it counts. */
    fun arriving(player: String): List<Do> {
        readyPlayers -= player
        return listOf()
    }

    /** [player]'s client lost this Paper for [reason] without being told to leave. */
    fun dropped(
        player: String,
        reason: String,
    ): List<Do> {
        readyPlayers -= player
        return listOf(Do.Lose(player, "it lost its Paper: $reason"))
    }

    /** Paper could not do what an attempt needs (it could not claim or resume), as [cause] says. It serves the whole game, so the game ends. */
    fun failed(cause: String): List<Do> = listOf(Do.Fail(cause, LossCause.BrokeWrapper(cause)))

    /** The Paper process ended with [code]. */
    fun exited(code: Int): List<Do> = listOf(Do.Fail("$name exited with code $code", LossCause.ExitedWrapper(code)))

    /** The Paper's boot limit, [BOOT_SECONDS], ran out. */
    fun bootTimedOut(): List<Do> =
        if (booted) listOf() else listOf(Do.Fail("the game was not ready within $BOOT_SECONDS s", LossCause.NEVER_READY))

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

        /** Paper claims [attempt]'s players: wiped, in its region, then leased. */
        data class Claim(
            val attempt: Long,
        ) : ToPaper

        /** [player] serves claims again. */
        data class Free(
            val player: String,
        ) : ToPlayers

        /** Every client was ready on the Paper once: the game booted, and the pool lends players. */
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

    companion object {
        /** How long the game may take, from its start until every client was ready on the Paper once, readiness included. */
        const val BOOT_SECONDS = 300L
    }
}
