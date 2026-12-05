package com.typewritermc.playtest

import com.typewritermc.playtest.wire.paceMillis
import de.infix.testBalloon.framework.core.TestCompartment
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.TestSuiteScope
import de.infix.testBalloon.framework.core.aroundAll
import de.infix.testBalloon.framework.core.invocation
import de.infix.testBalloon.framework.shared.TestElementName
import de.infix.testBalloon.framework.shared.TestRegistering
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.AttemptKind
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
 * the attempt's own. A failed attempt goes to the end of the pool's line and runs again on warm
 * clients, up to 4 attempts in total; a pass after a failure is flaky and fails the test like a
 * failure. [demonstrates] says what the case shows, in the run file. With [restartsPaper] the attempt
 * runs on a Paper of its own, which the body may kill and boot again with
 * [RequirementScope.restartPaper]; the shared Paper and every other attempt never notice. Each of [content] is
 * written for the attempt's players and runs on its Paper before the body, and is removed once the body ended; the
 * body reaches what it wrote as [RequirementScope.content]. With [fails] the attempt is declared to end with that
 * failure, judged once it settled: it passes when the failure comes, and fails when it settles cleanly or fails
 * another way. A requirement uses it only for a failure that shows after the body, such as work its settle hangs;
 * one the body meets it expects with `shouldThrow`.
 */
@Suppress("LongParameterList") // Each parameter after the sentence is a named option with a default.
@TestRegistering
fun TestSuiteScope.requirement(
    @TestElementName id: String,
    sentence: String,
    players: PlayerClaim = Players.count(1),
    demonstrates: Demonstrates = Demonstrates.HAPPY_PATH,
    restartsPaper: Boolean = false,
    content: List<AttemptContent> = emptyList(),
    fails: ExpectedFailure? = null,
    body: suspend RequirementScope.() -> Unit,
) = attempts(id, sentence, PoolSession.Claim(players, restartsPaper, content), demonstrates, listOf(body), fails)

/**
 * Registers one requirement whose attempt runs [bodies] in order on what it [claim]s; before each body after the
 * first the pool releases and claims the same players again, as the next attempt would get them. Only the
 * framework's own test kit runs more than one body, to prove the wipe.
 */
@TestRegistering
internal fun TestSuiteScope.attempts(
    @TestElementName id: String,
    sentence: String,
    claim: PoolSession.Claim,
    demonstrates: Demonstrates,
    bodies: List<suspend RequirementScope.() -> Unit>,
    fails: ExpectedFailure? = null,
) {
    (claim.players as? PlayerClaim.CountWrapper)?.let {
        require(
            it.value >= 1,
        ) { "$id claims ${it.value} players; a requirement claims at least 1" }
    }
    register(id, sentence, RequirementCode.of(bodies.first())) { session, kind ->
        session.attempt(PoolSession.Planned("$id $sentence", id, demonstrates, claim, bodies, kind, fails))
    }
}

/**
 * Registers one requirement whose bodies, made afresh for each attempt by [bodies], run side by side,
 * each as an attempt of its own on one player, reported as cases of their own: the pool claims and
 * leases their players at the same moment. Once all ended, [afterward] runs as one more attempt on
 * [afterwardPlayers]. Only the framework's own test kit runs attempts side by side, to prove what one
 * attempt does never changes another's verdict.
 */
@TestRegistering
internal fun TestSuiteScope.sideBySide(
    @TestElementName id: String,
    sentence: String,
    demonstrates: Demonstrates,
    bodies: () -> List<suspend RequirementScope.() -> Unit>,
    afterwardPlayers: PlayerClaim = Players.count(1),
    afterward: (suspend RequirementScope.() -> Unit)? = null,
) {
    register(id, sentence, RequirementCode.of(bodies)) { session, kind ->
        val made = bodies()
        val count = made.size + if (afterward == null) 0 else 1

        fun planned(
            number: Int,
            players: PlayerClaim,
            body: suspend RequirementScope.() -> Unit,
        ) = PoolSession.Planned(
            "$id $sentence (attempt $number of $count)",
            id,
            demonstrates,
            PoolSession.Claim(players),
            listOf(body),
            kind,
        )
        val ended = session.sideBySide(made.mapIndexed { index, body -> planned(index + 1, Players.count(1), body) })
        val failures = ended.mapNotNull { it.failure }
        failures.firstOrNull()?.let { first -> PoolSession.AttemptEnd(first.also { failures.drop(1).forEach(it::addSuppressed) }) }
            ?: afterward?.let { session.attempt(planned(count, afterwardPlayers, it)) }
            ?: PoolSession.AttemptEnd(null, paceMillis = kind.paceMillis)
    }
}

/**
 * Registers the test "[id] [sentence]": it makes the requirement's attempts as the run's policy asks,
 * each with [attempt], which returns how it ended. When they passed and the change under test is new
 * to the requirement or touched it, it runs once more at each of the plan's paces; every window must
 * hold at the same tick in every passing run, or the requirement is unsteady. It ends as the verdict
 * says. In a demo run it makes one attempt, its clients recording clips, and ends as that attempt did.
 * Which tests a run runs is testBalloon's selection (`cargo xtask e2e game --only`).
 */
private fun TestSuiteScope.register(
    id: String,
    sentence: String,
    code: RequirementCode,
    attempt: suspend (session: PoolSession, kind: AttemptKind) -> PoolSession.AttemptEnd,
) {
    val plan = RunPlan.current
    val testId = "$id $sentence"
    // A requirement whose code has no location (never in a built test source set) has no lines to touch.
    val lines =
        Throwable().stackTrace.firstOrNull(code::owns)?.let(RequirementSources.current::register)
            ?: { RequirementLines("", IntRange.EMPTY) }
    test(testId) {
        val session = session(id)
        if (plan.demo) {
            attempt(session, AttemptKind.DEMO).failure?.let { throw it }
            return@test
        }
        val ends = mutableListOf<PoolSession.AttemptEnd>()
        val verdict = plan.policy.attempt(plan.quarantines(id, testId)) { attempt(session, AttemptKind.VERDICT).also(ends::add).failure }
        val touched = plan.touches(lines(), ends.last().covered)
        val paced =
            if (verdict == Verdict.Passed &&
                touched
            ) {
                plan.paces.map { attempt(session, AttemptKind.PacedWrapper(it)) }
            } else {
                listOf()
            }
        val steadied = verdict.steadied(ends, paced, plan.pacing)
        session.concluded(testId, touched, plan.pacing, steadied.conclusion)
        steadied.conclude(code)
    }
}

private fun session(id: String): PoolSession =
    checkNotNull(
        currentSession,
    ) { "$id is not in the GameCompartment: register requirements in testSuite(compartment = { GameCompartment })" }.getOrThrow()
