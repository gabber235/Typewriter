package com.typewritermc.playtest

import skirout.harness.v1.wire.InputStep
import skirout.harness.v1.wire.Perception
import skirout.harness.v1.wire.ProbeAction
import skirout.harness.v1.wire.Region
import java.util.UUID

/**
 * A game standing in for the pool behind one [attempt] of one [player], so a body runs as a pool
 * session runs it, without a pool. Its client numbers its records as a real one does: [perceive] sends
 * the next one. Each probe and input makes it send the record [reacts] builds, when one is set, as the
 * effect a real client would perceive; a quit and a rejoin answer at once.
 */
internal class StandInGame : AttemptPool {
    val player = GamePlayer("gv-1", UUID(0, 1))

    /** The sequence number of the last record the stand in client sent. */
    var sequence = 0L
        private set

    /** What the stand in client perceives after each probe and input, built from the record's sequence number. */
    var reacts: ((Long) -> Perception)? = null

    val attempt =
        Attempt(
            this,
            AttemptLease(SubmissionId(1), listOf(player), Region(x = 0, z = 0)),
            RequirementCode.of(this),
        )

    /** The stand in client sends its next record, the one [record] builds from its sequence number. */
    fun perceive(record: (Long) -> Perception) {
        attempt.deliver(Attempt.Event.Perceived(player, record(++sequence)))
    }

    override suspend fun probe(
        players: List<GamePlayer>,
        action: ProbeAction,
    ) {
        reacts?.let(::perceive)
    }

    override suspend fun anchor(player: GamePlayer): Long = sequence

    override suspend fun input(
        player: GamePlayer,
        steps: List<InputStep>,
    ): Long {
        val before = sequence
        reacts?.let(::perceive)
        return before
    }

    override suspend fun quit(player: GamePlayer) = Unit

    override suspend fun rejoin(player: GamePlayer) = Unit
}
