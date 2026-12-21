package com.typewritermc.loader.work

import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.WorkSubjects
import com.typewritermc.loader.api.work.countedIn
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

val RuntimeBarrierTest by testSuite {
    test("a subject barrier waits for prior work while excluding its waiter and unrelated players") {
        withContext(Dispatchers.Default) {
            val work = InFlightWork()
            val runtime = work.of(WorkRuntime("engine"))
            val player = WorkSubject("minecraft", "player")
            val prior = runtime.begin("prior write", setOf(player))
            val unrelated = runtime.begin("other player", setOf(WorkSubject("minecraft", "other")))
            val started = CompletableDeferred<Unit>()
            try {
                val waiting =
                    async(Dispatchers.Default.countedIn(runtime, "barrier") + WorkSubjects(setOf(player))) {
                        started.complete(Unit)
                        runtime.awaitIdle(setOf(player), 2.seconds)
                    }
                started.await()
                waiting.isCompleted shouldBe false
                prior.end()
                withTimeout(5.seconds) { waiting.await() }
                work.items.single().name shouldBe "other player"
            } finally {
                prior.end()
                unrelated.end()
            }
        }
    }

    test("a stalled subject fails with the work that prevented a clean boundary") {
        val runtime = InFlightWork().of(WorkRuntime("engine"))
        val player = WorkSubject("minecraft", "player")
        val stalled = runtime.begin("stalled stored write", setOf(player))
        try {
            shouldThrow<IllegalStateException> { runtime.awaitIdle(setOf(player), 25.milliseconds) }.message.orEmpty() shouldContain
                "stalled stored write"
        } finally {
            stalled.end()
        }
    }
}
