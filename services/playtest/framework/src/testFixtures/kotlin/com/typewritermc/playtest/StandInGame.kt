package com.typewritermc.playtest

import kotlinx.coroutines.awaitCancellation
import skirout.harness.v1.wire.InputStep
import skirout.harness.v1.wire.Perception
import skirout.harness.v1.wire.ProbeAction
import skirout.harness.v1.wire.Region
import java.util.UUID
import kotlin.time.Duration

/**
 * A game standing in for the pool behind one [attempt] of [count] players, so a body runs as a pool
 * session runs it, without a pool. Each player's client numbers its records as a real one does:
 * [perceive] sends the next one. Each probe makes every player it names send the record [reacts] builds,
 * and each input its own player, when one is set, as the effect a real client would perceive; a quit and
 * a rejoin answer at once. An anchor works as the marker Paper sends on the game connection: the client
 * sends the record that covers everything Paper sent it before the marker, what it showed so far unless
 * [late] holds what Paper sent it that it shows only now, and answers with that record's number. As on
 * Paper, a player away since its quit gets no marker, so its anchor never answers. While [silent], the
 * game answers nothing at all, as a game that hangs; the attempt waits at most [answerLimit] for each answer.
 */
internal class StandInGame(
    count: Int = 1,
    answerLimit: Duration = ANSWER_LIMIT,
) : AttemptPool {
    val players = (1..count).map { GamePlayer("gv-$it", UUID(0, it.toLong())) }

    /** The first player, the only one of a game of one. */
    val player: GamePlayer get() = players.first()

    private val sent = players.associateWith { 0L }.toMutableMap()
    private val shown = mutableMapOf<GamePlayer, Perception>()

    /** The sequence number of the last record [player]'s stand in client sent. */
    val sequence: Long get() = sent.getValue(player)

    /** What a stand in client perceives after each probe and input, built from the record's sequence number. */
    var reacts: ((Long) -> Perception)? = null

    /** Per player, what Paper sent its client that it shows only in the record covering its next marker. */
    val late = mutableMapOf<GamePlayer, (Long) -> Perception>()

    /** Whether the game answers nothing, as one that hangs. */
    var silent = false

    private val away = mutableSetOf<GamePlayer>()

    val attempt =
        Attempt(
            this,
            AttemptLease(SubmissionId(1), players, Region(x = 0, z = 0)),
            RequirementCode.of(this),
            answerLimit,
        )

    /** The first player's stand in client sends its next record, the one [record] builds from its sequence number. */
    fun perceive(record: (Long) -> Perception) = perceive(player, record)

    /** [player]'s stand in client sends its next record, the one [record] builds from its sequence number. */
    fun perceive(
        player: GamePlayer,
        record: (Long) -> Perception,
    ) {
        val sequence = sent.getValue(player) + 1
        sent[player] = sequence
        val perception = record(sequence)
        shown[player] = perception
        attempt.deliver(Attempt.Event.Perceived(player, perception))
    }

    override suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    ) {
        answering()
        reacts?.let { record -> players.forEach { perceive(it, record) } }
    }

    override suspend fun anchor(player: GamePlayer): Long {
        answering()
        // Paper sends a player who left no marker.
        if (player in away) awaitCancellation()
        val covering = late.remove(player) ?: { sequence -> (shown[player] ?: Perception.partial()).copy(sequence = sequence) }
        perceive(player, covering)
        return sent.getValue(player)
    }

    override suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
    ): Long {
        answering()
        val before = sent.getValue(player)
        reacts?.let { perceive(player, it) }
        return before
    }

    override suspend fun quit(player: GamePlayer) {
        answering()
        away += player
    }

    override suspend fun rejoin(player: GamePlayer) {
        answering()
        away -= player
    }

    /** Waits forever while the game is [silent]. */
    private suspend fun answering() {
        if (silent) awaitCancellation()
    }
}
