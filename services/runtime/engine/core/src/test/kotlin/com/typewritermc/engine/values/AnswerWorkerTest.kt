package com.typewritermc.engine.values

import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import java.lang.ref.WeakReference
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

/** The one worker that answers readers, held by a formula that does not end until the test says so. */
private class HeldWorker : AutoCloseable {
    val scope = CoroutineScope(Dispatchers.Default)
    val graph = EngineGraph(Engine(EngineId("game")), emptyMap(), DemandGrace(Duration.ZERO)).also { it.answerOn(scope) { work -> work() } }
    private val started = CountDownLatch(1)
    private val release = CountDownLatch(1)

    suspend fun hold() {
        scope.async {
            graph.elsewhere {
                started.countDown()
                check(release.await(10, TimeUnit.SECONDS)) { "The test never released the worker." }
            }
        }
        runInterruptible(Dispatchers.IO) { check(started.await(5, TimeUnit.SECONDS)) }
    }

    fun release() = release.countDown()

    override fun close() {
        release()
        scope.cancel()
    }
}

/** Readers that leave work to a worker stuck in someone else's slow formula. */
val AnswerWorkerTest by testSuite {
    test("readers that gave up leave nothing behind, and one that still waits is answered") {
        HeldWorker().use { worker ->
            worker.hold()
            withContext(Dispatchers.Default) {
                val ran = AtomicInteger()
                val captured =
                    List(200) { index ->
                        val read = ByteArray(1024)
                        // Half of them have no time left at all, as every decision after the first slow one of a tick.
                        withTimeoutOrNull(if (index % 2 == 0) Duration.ZERO else 1.milliseconds) {
                            worker.graph.elsewhere { ran.addAndGet(read.size) }
                        }.shouldBeNull()
                        WeakReference(read)
                    }
                val live = async(start = CoroutineStart.UNDISPATCHED) { worker.graph.elsewhere { "answered" }.first }

                eventually(5.seconds) {
                    System.gc()
                    captured.count { it.get() != null } shouldBeLessThanOrEqual 1
                }

                worker.release()
                withTimeout(5.seconds) { live.await() } shouldBe "answered"
                ran.get() shouldBe 0
            }
        }
    }

    test("a reader that waits when the engine stops is told, also while the worker is still held") {
        HeldWorker().use { worker ->
            worker.hold()
            withContext(Dispatchers.Default) {
                val waiting =
                    async(start = CoroutineStart.UNDISPATCHED) { runCatching { worker.graph.elsewhere { "late" } }.exceptionOrNull() }

                worker.scope.cancel()

                withTimeout(5.seconds) { waiting.await() }.shouldBeInstanceOf<CancellationException>()
                withTimeout(5.seconds) { runCatching { worker.graph.elsewhere { "later" } }.exceptionOrNull() }
                    .shouldBeInstanceOf<CancellationException>()
            }
        }
    }
}
