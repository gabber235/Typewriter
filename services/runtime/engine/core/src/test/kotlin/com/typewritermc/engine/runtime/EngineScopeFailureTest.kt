package com.typewritermc.engine.runtime

import com.typewritermc.engine.runtime.testing.runtime
import com.typewritermc.loader.api.RuntimeHealth
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.api.common.AttributeKey
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.runTest

/** A deployment whose scope fails reports itself failed to its host, so a rollout replaces it. */
val EngineScopeFailureTest by testSuite {
    test("a part that throws in the deployment scope makes the deployment report failed with the cause") {
        runTest {
            val deploymentScope =
                engineScope(InFlightWork().of(WorkRuntime("engine")), OpenTelemetry.noop().serviceTelemetry("engine test"))
            val fixture = runtime(emptyList(), deploymentScope = deploymentScope)
            fixture.runtime.activate()

            deploymentScope.launch { throw IllegalStateException("part loop broke") }
            deploymentScope.coroutineContext.job.join()

            val health =
                fixture.runtime.health.value
                    .shouldBeInstanceOf<RuntimeHealth.Unhealthy>()
            health.reason shouldContain "IllegalStateException"
            health.reason shouldContain "part loop broke"
        }
    }

    test("a part that throws in the deployment scope leaves its stack trace in telemetry") {
        runTest {
            TelemetryTestHarness.create().use { harness ->
                val deploymentScope = engineScope(InFlightWork().of(WorkRuntime("engine")), harness.telemetry)

                deploymentScope.launch { throw IllegalStateException("part loop broke") }
                deploymentScope.coroutineContext.job.join()

                val stackTraces =
                    harness.finishedSpans().flatMap { span ->
                        span.events.mapNotNull { it.attributes.get(AttributeKey.stringKey("exception.stacktrace")) }
                    }
                val stackTrace = stackTraces.single()
                stackTrace shouldContain "IllegalStateException: part loop broke"
                stackTrace shouldContain "at com.typewritermc.engine.runtime.EngineScopeFailureTest"
            }
        }
    }
}
