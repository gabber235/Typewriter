package com.typewritermc.playtest

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.harness.v1.test_run.Demonstrates
import skirout.harness.v1.test_run.LossCause
import skirout.harness.v1.wire.Message
import skirout.harness.v1.wire.PaperLoss
import skirout.harness.v1.wire.PlayerEvent
import java.nio.file.Files
import kotlin.time.Duration.Companion.seconds

val PaperLossTest by testSuite {
    test("an attempt whose Paper is lost while it settles ends as PaperLost, though no settle answer ever comes") {
        withContext(Dispatchers.IO) {
            ScriptedPool(Files.createTempDirectory("pool"), "this run").use { pool ->
                val session = PoolSession.open(pool.settings)
                // Apart from the test's scope, so a settle that never ends fails the test at its timeout instead of hanging it.
                val ended =
                    CoroutineScope(Dispatchers.IO).async {
                        session.attempt(
                            PoolSession.Planned(
                                testId = "LOST-1",
                                requirement = "LOST-1 a lost Paper ends its attempt",
                                demonstrates = Demonstrates.FAILURE,
                                claim = PoolSession.Claim(Players.count(1)),
                                bodies = listOf {},
                            ),
                        )
                    }
                pool.lease("gv-1")
                pool.receive<Message.SettleWrapper>()

                val loss = PaperLoss(cause = LossCause.ExitedWrapper(137), detail = "it exited", log = "paper.log")
                pool.send(Message.PlayerEventWrapper(PlayerEvent(player = "gv-1", happened = PlayerEvent.Happened.PaperLostWrapper(loss))))

                withTimeout(10.seconds) { ended.await() }.failure.shouldBeInstanceOf<PaperLost>()
            }
        }
    }
}
