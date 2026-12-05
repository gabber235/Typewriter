package com.typewritermc.engine.session

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.Derive
import com.typewritermc.identity.EngineId
import com.typewritermc.services.libs.communicator.kv.LeaseState
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import java.time.Instant

/**
 * Session presence as rows of the engine graph: the sessions this engine claims, known without the broker, and the
 * followed sessions of each protagonist the graph demands, which have no answer until their follow caught up.
 */
val PresenceTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val kim = protagonist("kim")
    val elsewhere = EngineId("engine-b")
    val since = Instant.EPOCH

    test(
        "a presence read before its follow caught up has no answer, and protagonists a derive opened together get their sessions in one advance",
    ) {
        EventHarness().use { events ->
            val both = Derive { reads -> listOf(sam, kim).map { runCatching { reads.read(Online(it)) } }.map { it.getOrThrow() } }
            events.observe(both)

            shouldThrow<NotLoaded> { events.read(both) }
            events.followed shouldBe setOf(sam, kim)

            events.report(
                PresenceChange.Put(sessionOf(sam), SessionEntry(LeaseState.Held(elsewhere, since), SessionValue(sam, since))),
                PresenceChange.Caught(sam),
            )
            shouldThrow<NotLoaded> { events.read(Online(sam)) }

            events.report(PresenceChange.Caught(kim))
            events.read(both) shouldBe listOf(true, false)
        }
    }

    test("this engine's claims answer without the broker; other holders come from the followed sessions, and a vacant session has none") {
        EventHarness(held = setOf(alex)).use { events ->
            events.read(Online(alex)) shouldBe true
            events.followed shouldBe emptySet()

            val holders = events.observe(HoldersOf(sam))
            shouldThrow<NotLoaded> { events.read(HoldersOf(sam)) }
            events.report(
                PresenceChange.Put(sessionOf(sam), SessionEntry(LeaseState.Vacant(elsewhere), SessionValue(sam, since))),
                PresenceChange.Caught(sam),
            )
            events.read(HoldersOf(sam)) shouldBe emptySet()
            events.read(Online(sam)) shouldBe true

            events.report(PresenceChange.Put(sessionOf(sam), SessionEntry(LeaseState.Held(elsewhere, since), SessionValue(sam, since))))
            events.read(HoldersOf(sam)) shouldBe setOf(elsewhere)

            holders.close()
            events.afterGrace()
            events.followed shouldBe emptySet()
            shouldThrow<NotLoaded> { events.read(Online(sam)) }
        }
    }
}
