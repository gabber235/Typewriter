package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.Message
import java.nio.file.Files
import kotlin.time.Duration.Companion.seconds

val ContentLeftLiveTest by testSuite {
    test("content whose removal fails ends the session: its attempt fails naming the content and why, and no later attempt is queued") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings)
                val events = mutableListOf<String>()
                val planned = { id: String ->
                    PoolSession.Planned(
                        testId = "$id content left live",
                        requirement = id,
                        demonstrates = Demonstrates.FAILURE,
                        players = Players.count(1),
                        bodies = listOf { events += "body" },
                        content = listOf(StandInContent(events, removalFails = true)),
                    )
                }
                val first = CoroutineScope(Dispatchers.IO).async { session.attempt(planned("LEFT-1")) }
                pool.lease("gv-1")

                val left = withTimeout(10.seconds) { first.await() }.shouldBeInstanceOf<GameUnavailable>()
                left.message shouldContain "content stand-in is still live"
                left.message shouldContain "the stand in content stand-in could not be removed"
                pool.receive<Message.ResultWrapper>().value.failure shouldContain "content stand-in is still live"

                val later = withTimeout(10.seconds) { session.attempt(planned("LEFT-2")) }
                later.shouldBeInstanceOf<GameUnavailable>().message shouldBe left.message
                events shouldBe listOf("write stand-in for gv-1", "body", "remove stand-in")

                // The next message the pool hears is the session's end: it never submitted the later attempt.
                val ending = CoroutineScope(Dispatchers.IO).async { session.end() }
                pool.next() shouldBe Message.END
                pool.send(Message.ENDED)
                withTimeout(10.seconds) { ending.await() }
            }
        }
    }

    test("an attempt already submitted when content was left live fails once leased without running its body, and frees its players") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings)
                val events = mutableListOf<String>()
                val planned = { id: String, content: List<AttemptContent> ->
                    PoolSession.Planned(
                        testId = id,
                        requirement = id,
                        demonstrates = Demonstrates.FAILURE,
                        players = Players.count(1),
                        bodies = listOf { events += "body of $id" },
                        content = content,
                    )
                }
                val first =
                    CoroutineScope(Dispatchers.IO).async {
                        session.attempt(planned("LEFT-1", listOf(StandInContent(events, removalFails = true))))
                    }
                val firstSubmitted = pool.receive<Message.SubmitWrapper>().value
                val queued = CoroutineScope(Dispatchers.IO).async { session.attempt(planned("QUEUED-1", listOf())) }
                val queuedSubmitted = pool.receive<Message.SubmitWrapper>().value
                pool.lease(firstSubmitted.submission, "gv-1")
                val left = withTimeout(10.seconds) { first.await() }.shouldBeInstanceOf<GameUnavailable>()
                pool.receive<Message.ResultWrapper>().value.submission shouldBe firstSubmitted.submission

                pool.lease(queuedSubmitted.submission, "gv-1")

                withTimeout(10.seconds) { queued.await() } shouldBe left
                val result = pool.receive<Message.ResultWrapper>().value
                result.submission shouldBe queuedSubmitted.submission
                result.failure shouldContain "content stand-in is still live"
                events shouldBe listOf("write stand-in for gv-1", "body of LEFT-1", "remove stand-in")
            }
        }
    }
}
