package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.wire.Answer
import skirout.harness.v1.wire.Ask
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.PaperAsk
import skirout.harness.v1.wire.PlayerEvent
import java.nio.file.Files
import java.util.UUID
import kotlin.time.Duration.Companion.seconds

val AwaitQuietTest by testSuite {
    test("awaiting quiet while a player's work stays busy fails with hung work naming it, and only once") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings)
                var hung: WorkHung? = null
                val ended =
                    CoroutineScope(
                        Dispatchers.IO,
                    ).async { session.attempt(planned { hung = shouldThrow<WorkHung> { awaitQuiet() } }) }
                pool.lease("gv-1")

                val busy =
                    PlayerEvent.Happened.WorkHung(
                        work = "chain ping",
                        beganAfter = 30,
                        limit = PlayerEvent.Happened.WorkHung.Limit.SETTLE,
                    )
                pool.answerQuiet(PlayerEvent(player = "gv-1", happened = PlayerEvent.Happened.WorkHungWrapper(busy)))
                pool.settle()

                withTimeout(10.seconds) { ended.await() }.failure shouldBe null
                hung?.report.orEmpty() shouldContain "\"chain ping\""
            }
        }
    }

    test("awaiting quiet returns once the players' work is quiet") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings)
                var returned = false
                val ended =
                    CoroutineScope(Dispatchers.IO).async {
                        session.attempt(
                            planned {
                                awaitQuiet()
                                returned = true
                            },
                        )
                    }
                pool.lease("gv-1")

                pool.answerQuiet()
                pool.settle()

                withTimeout(10.seconds) { ended.await() }
                returned shouldBe true
            }
        }
    }
}

/** One attempt of one player running [body]. */
private fun planned(body: suspend RequirementScope.() -> Unit) =
    PoolSession.Planned(
        testId = "QUIET-1",
        requirement = "QUIET-1 awaiting quiet",
        demonstrates = Demonstrates.FAILURE,
        claim = PoolSession.Claim(Players.count(1)),
        bodies = listOf(body),
    )

/** Answers the session's wait for gv-1's quiet, after first sending [happened] on the way. */
private fun ScriptedPool.answerQuiet(vararg happened: PlayerEvent) {
    val asked = receive<Message.RequestWrapper>().value
    asked.ask shouldBe Ask.PaperWrapper(PaperAsk.createQuiet(players = listOf(UUID.nameUUIDFromBytes("gv-1".toByteArray()).toString())))
    happened.forEach { send(Message.PlayerEventWrapper(it)) }
    send(Message.createReply(request = asked.id, answer = Answer.QUIET))
}

/** Answers the attempt's end settle as quiet. */
private fun ScriptedPool.settle() {
    val settle = receive<Message.SettleWrapper>().value
    send(Message.createSettled(id = settle.id, covered = listOf()))
}
