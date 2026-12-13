package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.TestCompartment
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.core.aroundAll
import de.infix.testBalloon.framework.core.invocation
import de.infix.testBalloon.framework.shared.TestElementName
import de.infix.testBalloon.framework.shared.TestRegistering
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.PlayerClaim

/**
 * The compartment every game requirement registers in. Its tests start at once and each waits in the
 * pool for its players; one pool session serves the whole test JVM and, once every test finished,
 * has the pool write the run's `TestRun`.
 */
object GameCompartment : TestCompartment(
    name = "Game",
    testConfig =
        TestConfig
            .invocation(TestConfig.Invocation.Concurrent)
            .aroundAll { all ->
                // testBalloon drops a compartment's own failure, so a session that cannot open fails
                // every requirement instead, each with the reason.
                val session = runCatching { PoolSession.open() }
                currentSession = session
                all()
                session.getOrNull()?.end()
            },
)

/** The test JVM's pool session, once the [GameCompartment] opened it. */
@Volatile
private var currentSession: Result<PoolSession>? = null

/**
 * Registers one requirement as one testBalloon test named "[id] [sentence]". Its body runs in this
 * test JVM once the pool has the [players] it claims free, each wiped and standing in a region of the world that is
 * the attempt's own. A failed attempt goes to the end of the pool's queue and runs again on warm
 * clients, up to 4 attempts in total; a pass after a failure is flaky and fails the test like a
 * failure. [demonstrates] says what the case shows, in the run file. Each of [content] is written for the
 * attempt's players before the body and removed once the body ended, however it ended; an attempt that
 * cannot remove its content fails, and so does every attempt after it in this test JVM, without running.
 */
@TestRegistering
fun TestSuiteScope.requirement(
    @TestElementName id: String,
    sentence: String,
    players: PlayerClaim = Players.count(1),
    demonstrates: Demonstrates = Demonstrates.HAPPY_PATH,
    content: List<AttemptContent> = emptyList(),
    body: suspend RequirementScope.() -> Unit,
) = attempts(id, sentence, players, demonstrates, listOf(body), content)

/**
 * Registers one requirement whose attempt runs [bodies] in order, each with [content] written around it; before each body after the first the
 * pool releases and claims the same players again, as the next attempt would get them. Only the
 * framework's own test kit runs more than one body, to prove the wipe.
 */
@TestRegistering
internal fun TestSuiteScope.attempts(
    @TestElementName id: String,
    sentence: String,
    players: PlayerClaim,
    demonstrates: Demonstrates,
    bodies: List<suspend RequirementScope.() -> Unit>,
    content: List<AttemptContent> = emptyList(),
) {
    (players as? PlayerClaim.CountWrapper)?.let {
        require(
            it.value >= 1,
        ) { "$id claims ${it.value} players; a requirement claims at least 1" }
    }
    register(id, sentence, RequirementCode.of(bodies.first())) { session ->
        session.attempt(PoolSession.Planned("$id $sentence", id, demonstrates, players, bodies, content))
    }
}

/**
 * Registers the test "[id] [sentence]": it makes the requirement's attempts as the run's policy asks,
 * each with [attempt], which returns why it failed, or null. It ends as the verdict says. Which tests a
 * run runs is testBalloon's selection (`cargo xtask e2e game --only`).
 */
private fun TestSuiteScope.register(
    id: String,
    sentence: String,
    code: RequirementCode,
    attempt: suspend (session: PoolSession) -> Throwable?,
) {
    val plan = RunPlan.current
    val testId = "$id $sentence"
    test(testId) {
        val session = session(id)
        val verdict = plan.policy.attempt(plan.quarantines(id, testId)) { attempt(session) }
        session.concluded(testId, verdict.conclusion)
        verdict.conclude(code)
    }
}

private fun session(id: String): PoolSession =
    checkNotNull(
        currentSession,
    ) { "$id is not in the GameCompartment: register requirements in testSuite(compartment = { GameCompartment })" }.getOrThrow()
