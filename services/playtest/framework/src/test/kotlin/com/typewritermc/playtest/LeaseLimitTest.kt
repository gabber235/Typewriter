package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.Message
import java.nio.file.Files
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

val LeaseLimitTest by testSuite {
    test("a pool that never leases an attempt its players fails it once the lease limit ran out, and every later attempt at once") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings, leaseLimit = 300.milliseconds)
                val planned = { id: String ->
                    PoolSession.Planned(
                        testId = "$id never leased",
                        requirement = id,
                        demonstrates = Demonstrates.FAILURE,
                        players = Players.count(1),
                        bodies = listOf { error("the body of an attempt that was never leased runs") },
                    )
                }

                val unleased = withTimeout(10.seconds) { session.attempt(planned("HANG-1")) }
                pool.receive<Message.SubmitWrapper>()

                unleased.shouldBeInstanceOf<GameUnavailable>().message shouldContain "no lease of its players within 300ms"
                withTimeout(1.seconds) { session.attempt(planned("HANG-2")) } shouldBe unleased
            }
        }
    }
}
