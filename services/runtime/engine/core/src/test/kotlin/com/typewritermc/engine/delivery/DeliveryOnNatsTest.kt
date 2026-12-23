package com.typewritermc.engine.delivery

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.LostReply
import com.typewritermc.engine.session.HoldersOf
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.Delivered
import com.typewritermc.events.Recipient
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

/**
 * Events between engines through a real nats-server and the client production uses. The rules of retries, order and
 * stale sessions are proven on virtual time in DeliveryTest.
 */
val DeliveryOnNatsTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("DELIVER-1 an event whose reply is lost and whose engine then restarts ran once, and its sender is told it may have run") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val session = sessions.player()
            val before = DeliveryEngine.start(sessions, "engine-a")
            sessions.joined(before.engine, session)
            lateinit var after: DeliveryEngine
            val sender =
                DeliveryEngine.start(sessions, "engine-b") { transport ->
                    LostReply(transport) {
                        sessions.store.eventually { before.heard.isNotEmpty() }
                        before.close()
                        after = DeliveryEngine.start(sessions, "engine-a", mapOf(session to sessions.store.clock().instant()))
                        sessions.joined(after.engine, session)
                    }
                }

            val result = sender.send(Said(session.protagonist, "hello"))

            before.heard + after.heard shouldBe listOf("hello")
            result shouldBe SendResult.Answered(mapOf(Recipient(EngineId("engine-a"), setOf(session)) to Delivered.Unknown))
            sender.close()
            after.close()
        }
    }

    test("DELIVER-2 an event emitted about a player on another engine runs there, and the next one follows the player to a new engine") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val old = DeliveryEngine.start(sessions, "engine-a")
            val sender = DeliveryEngine.start(sessions, "engine-b")
            val new = DeliveryEngine.start(sessions, "engine-c")
            val session = sessions.player()
            val holders = { engine: DeliveryEngine ->
                runCatching { engine.runtime.graph.read(HoldersOf(session.protagonist)) }.getOrNull()
            }
            sessions.joined(old.engine, session)

            sender.runtime.emit(Said(session.protagonist, "first"))
            sessions.store.eventually { old.heard.isNotEmpty() }
            sessions.joined(new.engine, session)
            old.engine.online.quit(session)
            // The bucket names the new holder before the sender's own view of it does, and the view decides.
            sessions.store.eventually { holders(sender) == setOf(new.engine.id) }
            sender.runtime.emit(Said(session.protagonist, "second"))

            sessions.store.eventually { new.heard.isNotEmpty() }
            old.heard shouldBe listOf("first")
            new.heard shouldBe listOf("second")
            sender.heard shouldBe emptyList()
            listOf(old, sender, new).forEach { it.close() }
        }
    }

    test("DELIVER-3 an event for every holder runs once on each engine that holds a session of its player, with a result for each") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val first = DeliveryEngine.start(sessions, "engine-a")
            val second = DeliveryEngine.start(sessions, "engine-b")
            val sender = DeliveryEngine.start(sessions, "engine-c")
            val game = sessions.player()
            val other = Session(game.protagonist, SessionId("other"))
            val third = Session(game.protagonist, SessionId("third"))
            sessions.joined(first.engine, game)
            sessions.joined(first.engine, other)
            sessions.joined(second.engine, third)

            val result = sender.send(Said(game.protagonist, "hello"), SendTo.Every)

            result shouldBe
                SendResult.Answered(
                    mapOf(
                        Recipient(EngineId("engine-a"), setOf(game, other)) to Delivered.Done,
                        Recipient(EngineId("engine-b"), setOf(third)) to Delivered.Done,
                    ),
                )
            listOf(first.heard, second.heard, sender.heard) shouldBe listOf(listOf("hello"), listOf("hello"), emptyList())
            listOf(first, second, sender).forEach { it.close() }
        }
    }
}
