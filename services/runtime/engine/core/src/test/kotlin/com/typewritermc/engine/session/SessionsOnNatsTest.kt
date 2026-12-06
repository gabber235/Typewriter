package com.typewritermc.engine.session

import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.identity.EngineId
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.testing.RequestKind
import com.typewritermc.services.libs.communicator.testing.SentRequest
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.seconds

/**
 * Sessions through a real nats-server and the client production uses, end to end. Keys live minutes, so whatever must
 * still be there is; what must end is waited for with a bound far above the vacancy. Every ordering and timing rule is
 * proven on virtual time in LeasesTest and SessionKeeperTest.
 */
val SessionsOnNatsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    val harness = testFixture { SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER) }

    test(
        "SESSION-NATS a session moves to another engine, stays there once the old engine's late quit reached the broker, and ends after the vacancy",
    ) {
        harness().createBucket()
        val old = harness().engine("engine-a")
        val new = harness().engine("engine-b")
        val session = harness().player()
        val protagonist = session.protagonist
        val key = sessionKey(protagonist, session.id)
        harness().joined(old, session)
        val began =
            harness()
                .entry(protagonist, session.id)
                .shouldNotBeNull()
                .value.since

        // Cut off, the old engine cannot see the move, so its quit later reaches a key the new engine holds.
        old.buckets.unreachable = true
        harness().joined(new, session)
        old.online.quit(session)
        val reads = old.buckets.sent.count { it == SentRequest(RequestKind.READ, key) }
        old.buckets.unreachable = false
        harness().store.eventually { old.buckets.sent.count { it == SentRequest(RequestKind.READ, key) } > reads }

        val moved = harness().entry(protagonist, session.id).shouldNotBeNull()
        moved.holder shouldBe EngineId("engine-b")
        moved.value.since shouldBe began
        harness().holders(new, protagonist) shouldBe setOf(EngineId("engine-b"))

        new.online.quit(session)
        harness().store.eventually(
            within = harness().timings.lease.vacancy + 30.seconds,
        ) { harness().entry(protagonist, session.id) == null }
    }
}
