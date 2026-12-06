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
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.AppliedPublication
import skirout.harness.v1.wire.Message
import java.nio.file.Files
import kotlin.time.Duration.Companion.seconds

val ContentLeftLiveTest by testSuite {
    test("content whose removal fails ends the session: its attempt fails naming the content and why, and no later attempt is queued") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings)
                val events = mutableListOf<String>()

                fun planned(id: String) =
                    PoolSession.Planned(
                        testId = "$id content left live",
                        requirement = id,
                        demonstrates = Demonstrates.FAILURE,
                        claim = PoolSession.Claim(Players.count(1), content = listOf(StandInContent(events, removalFails = true))),
                        bodies = listOf { events += "body" },
                    )
                val first = CoroutineScope(Dispatchers.IO).async { session.attempt(planned("LEFT-1")) }
                pool.lease("gv-1", applied = AppliedPublication(publication = "mine", tick = 0))
                pool.answer(Answer.EXPECTING)
                pool.answer(Answer.REPORTED)
                pool.settleQuiet()

                val ended = withTimeout(10.seconds) { first.await() }
                val left = ended.failure.shouldBeInstanceOf<GameUnavailable>()
                left.message shouldContain "content stand-in is still live"
                left.message shouldContain "the stand in content could not be removed"
                pool.receive<Message.ResultWrapper>().value.failure shouldContain "content stand-in is still live"

                val later = withTimeout(10.seconds) { session.attempt(planned("LEFT-2")) }
                later.failure.shouldBeInstanceOf<GameUnavailable>().message shouldBe left.message
                events shouldBe listOf("write for gv-1", "body", "remove")

                // The next message the pool hears is the session's end: it never queued the later attempt.
                val ending = CoroutineScope(Dispatchers.IO).async { session.end() }
                pool.next() shouldBe Message.END
                pool.send(Message.ENDED)
                withTimeout(10.seconds) { ending.await() }
            }
        }
    }
}
