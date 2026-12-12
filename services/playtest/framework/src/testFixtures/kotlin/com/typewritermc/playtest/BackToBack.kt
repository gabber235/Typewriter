package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.shared.TestElementName
import de.infix.testBalloon.framework.shared.TestRegistering
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.PlayerClaim

/**
 * Registers a requirement of the framework's own test kit that runs [first] and then [then] on the same
 * [players]: between the two the pool releases and claims them again exactly as the next attempt would
 * get them, wiped and in a new region. What [first] leaves behind and [then] still finds is a leak.
 */
@TestRegistering
fun TestSuiteScope.backToBack(
    @TestElementName id: String,
    sentence: String,
    players: PlayerClaim = Players.count(1),
    demonstrates: Demonstrates = Demonstrates.HAPPY_PATH,
    first: suspend RequirementScope.() -> Unit,
    then: suspend RequirementScope.() -> Unit,
) = attempts(id, sentence, players, demonstrates, listOf(first, then))
