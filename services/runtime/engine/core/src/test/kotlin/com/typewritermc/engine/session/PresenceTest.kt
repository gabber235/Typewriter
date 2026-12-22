package com.typewritermc.engine.session

import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.eventEntry
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.ProtagonistLeftDefinition
import com.typewritermc.identity.EngineId
import com.typewritermc.services.libs.communicator.kv.LeaseState
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import java.time.Instant

/**
 * Who is online and who holds them, as an engine's graph reads it from the claims it holds and the sessions it follows,
 * with no broker: the follow reports only what a test reports.
 */
val PresenceTest by testSuite {
    val alex = protagonist("alex")
    val bob = protagonist("bob")
    val other = EngineId("engine-b")

    test("PRESENCE-1 a protagonist this engine holds is online without the broker; another has no answer until its follow caught up") {
        EventHarness().use { events ->
            events.observe(Online(bob)).use {
                val beforeCaught = runCatching { events.read(Online(bob)) }.exceptionOrNull()
                events.report(PresenceChange.Opened(bob), PresenceChange.Caught(bob))

                events.read(Online(alex)) shouldBe true
                (beforeCaught is NotLoaded) shouldBe true
                events.read(Online(bob)) shouldBe false
            }
        }
    }

    test(
        "PRESENCE-2 the holders of a followed protagonist are the engines holding its sessions; a vacant session is online with no holder",
    ) {
        EventHarness().use { events ->
            val row = SessionEntry(LeaseState.Held(other, Instant.EPOCH, "run", "claim"), SessionValue(bob, Instant.EPOCH))
            events.observe(HoldersOf(bob)).use {
                events.report(PresenceChange.Opened(bob), PresenceChange.Caught(bob), PresenceChange.Put(sessionOf(bob), row))
                val holding = events.read(HoldersOf(bob))

                events.report(PresenceChange.Put(sessionOf(bob), row.copy(state = LeaseState.Vacant(other))))

                holding shouldBe setOf(other)
                events.read(HoldersOf(bob)).shouldBeEmpty()
                events.read(Online(bob)) shouldBe true
            }
        }
    }

    test("PRESENCE-3 a follow ends once its reader is gone for the grace, and a new one has no answer until it catches up again") {
        EventHarness().use { events ->
            events.observe(Online(bob)).use { events.report(PresenceChange.Opened(bob), PresenceChange.Caught(bob)) }
            val graced = events.followed

            events.afterGrace()
            val ended = events.followed
            events.report(PresenceChange.Closed(bob))

            graced shouldBe setOf(bob)
            ended.shouldBeEmpty()
            events.observe(Online(bob)).use { shouldThrow<NotLoaded> { events.read(Online(bob)) } }
        }
    }

    test("PRESENCE-5 a follow that ends and is demanded again before the reader saw it end keeps its answer") {
        EventHarness().use { events ->
            events.observe(Online(bob)).use { events.report(PresenceChange.Opened(bob), PresenceChange.Caught(bob)) }
            events.afterGrace()

            events.observe(Online(bob)).use {
                events.read(Online(bob)) shouldBe false
                events.followed shouldBe setOf(bob)
            }
        }
    }

    test("PRESENCE-4 an engine follows a protagonist it holds only while a published entry could run on its leave") {
        EventHarness(Event_startHandler()).use { events ->
            val none = events.followed
            events.publish(FormulaPublication(eventEntry<ProtagonistLeft>("on leave", ProtagonistLeftDefinition.id)).content())
            val published = events.followed

            events.publish(FormulaPublication(saidEntry("on said")).content())
            events.afterGrace()

            none.shouldBeEmpty()
            published shouldBe setOf(alex)
            events.followed.shouldBeEmpty()
        }
    }
}
