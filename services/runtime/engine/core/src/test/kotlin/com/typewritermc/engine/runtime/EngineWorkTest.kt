package com.typewritermc.engine.runtime

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.testing.minecraftSubject
import com.typewritermc.loader.api.work.testing.running
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import io.opentelemetry.api.OpenTelemetry
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlin.coroutines.Continuation
import kotlin.coroutines.ContinuationInterceptor
import kotlin.coroutines.resume
import kotlin.time.Duration.Companion.milliseconds

/** Every task an engine runs counts as in flight work of its host, from the moment it is dispatched until it ran. */
val EngineWorkTest by testSuite {
    test("a task of an engine counts for the subjects of its coroutine from its dispatch until it ran") {
        val work = InFlightWork()
        val scope = engineScope(work.of(WorkRuntime("engine")), OpenTelemetry.noop().serviceTelemetry("engine test"))
        val player = minecraftSubject("8d6c")
        val parked = CompletableDeferred<Continuation<Unit>>()
        val whileRunning = CompletableDeferred<Set<Pair<String, Set<WorkSubject>?>>>()

        val job =
            scope.launch(WorkSubjects(setOf(player)) + CoroutineName("join")) {
                suspendCancellableCoroutine { parked.complete(it) }
                whileRunning.complete(work.running)
            }
        val continuation = parked.await()
        // Parked, the task waits on nothing it caused: once its first run ended, nothing counts.
        while (work.count > 0) delay(1.milliseconds)
        continuation.resume(Unit)
        job.join()
        while (work.count > 0) delay(1.milliseconds)
        scope.cancel()

        whileRunning.await() shouldBe setOf("engine task join" to setOf(player))
    }

    test("a task on a narrowed view of an engine's dispatcher counts as well") {
        val work = InFlightWork()
        val scope = engineScope(work.of(WorkRuntime("engine")), OpenTelemetry.noop().serviceTelemetry("engine test"))
        val narrowed = (scope.coroutineContext[ContinuationInterceptor] as CoroutineDispatcher).limitedParallelism(1)
        var whileRunning = setOf<String>()

        scope.launch { withContext(narrowed + CoroutineName("narrowed")) { whileRunning = work.running.map { it.first }.toSet() } }.join()
        scope.cancel()

        whileRunning shouldContain "engine task narrowed"
    }
}
