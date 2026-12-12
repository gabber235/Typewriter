package com.typewritermc.playtest.pool

import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.PlayerClaim
import skirout.harness.v1.wire.Submit

/**
 * Submission [submission] of a one player requirement whose test id is [testId], such as
 * `PROBE-1 a chat line reaches the player`, whose requirement is the id's first word.
 */
fun submitted(
    submission: Long,
    testId: String,
    demonstrates: Demonstrates = Demonstrates.HAPPY_PATH,
): Submit =
    Submit.partial(
        submission = submission,
        testId = testId,
        requirement = testId.substringBefore(' '),
        players = count(1),
        demonstrates = demonstrates,
    )

/** A claim for [players] players. */
fun count(players: Int): PlayerClaim = PlayerClaim.CountWrapper(players)
