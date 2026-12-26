package com.typewritermc.realm.storage

import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import com.typewritermc.services.libs.utils.RetryPolicy
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.longs.shouldBeGreaterThan
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import kotlin.time.Duration.Companion.seconds

val RetriesTest by testSuite {
    test("work that fails is tried again until it is done, waiting in between") {
        TelemetryTestHarness.create().use { harness ->
            runTest {
                var tries = 0

                Retries(harness.telemetry, RetryPolicy.fixed(1.seconds)).until("test.work", "test-work-failed") {
                    if (++tries < 3) error("The database is away")
                }

                tries shouldBe 3
                currentTime shouldBeGreaterThan 0
            }
        }
    }
}
