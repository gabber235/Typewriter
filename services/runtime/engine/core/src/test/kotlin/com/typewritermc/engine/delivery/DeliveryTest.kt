package com.typewritermc.engine.delivery

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.LostReply
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.events.Delivered
import com.typewritermc.events.Origin
import com.typewritermc.events.Param
import com.typewritermc.events.Recipient
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.events.deny
import com.typewritermc.events.pass
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.test.TestScope

/** The rules of delivery between engines, on virtual time over a sessions bucket and a broker in memory. */
val DeliveryTest by testSuite {
    test("DELIVER-4 a lost reply is asked for again and the event still ran once, with its result known") {
        val sessions = testScope.sessions()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b") { LostReply(it, lost = 3) }
        val session = sessions.player()
        sessions.joined(holder.engine, session)

        sender.send(Said(session.protagonist, "hello")) shouldBe answered("engine-a", session, Delivered.Done)

        holder.heard shouldBe listOf("hello")
    }

    test("DELIVER-5 a retry after the player moved away gets the first result, and the new engine never runs the event") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val old = DeliveryEngine.start(sessions, "engine-a")
        val new = DeliveryEngine.start(sessions, "engine-c")
        val sender =
            DeliveryEngine.start(sessions, "engine-b") { transport ->
                LostReply(transport) {
                    sessions.store.settle()
                    sessions.joined(new.engine, session)
                    old.engine.online.quit(session)
                    sessions.store.settle()
                }
            }
        sessions.joined(old.engine, session)

        sender.send(Said(session.protagonist, "hello")) shouldBe answered("engine-a", session, Delivered.Done)

        old.heard to new.heard shouldBe (listOf("hello") to emptyList())
    }

    test("DELIVER-6 events about one player are admitted in the order they were sent while another player's do not wait") {
        val sessions = testScope.sessions()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val slow = sessions.player()
        val other = sessions.player()
        val sender = DeliveryEngine.start(sessions, "engine-b") { LostReply(it, lost = 1) }
        sessions.joined(holder.engine, slow)
        sessions.joined(holder.engine, other)
        // The first exchange is lost, so the second event of the same player waits for its retry.
        sender.runtime.emit(Said(slow.protagonist, "one"))
        sender.runtime.emit(Said(slow.protagonist, "two"))
        sender.runtime.emit(Said(other.protagonist, "other"))

        sessions.store.eventually { holder.heard.size == 3 }

        holder.heard.filter { it != "other" } shouldBe listOf("one", "two")
        holder.heard.indexOf("other") shouldBe 1
    }

    test("DELIVER-7 a session its engine claimed again after the event was sent refuses the event, which runs nowhere") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        // The sender knows the first claim and is cut off from the second.
        sender.send(Said(session.protagonist, "first"))
        sender.engine.buckets.unreachable = true
        sender.engine.buckets.dropWatches()
        holder.engine.online.quit(session)
        sessions.joined(holder.engine, session)

        sender.send(Said(session.protagonist, "second")) shouldBe answered("engine-a", session, MOVED)

        holder.heard shouldBe listOf("first")
    }

    test("DELIVER-8 what the rules did comes back: denied, failed, and not handled when none ran") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val denies = verdict(Said::class) { said, _ -> if (said.message == "denied") deny(reason("quiet")) else pass() }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(denies))
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        holder.onSaid = { if (it.message == "failed") error("broken rule") }

        sender.send(Said(session.protagonist, "denied")) shouldBe answered("engine-a", session, Delivered.Denied(reason("quiet")))
        sender.send(Said(session.protagonist, "failed")) shouldBe
            answered("engine-a", session, failed("rule_failed", "A rule failed on the event."))
        holder.send(Poke(session.protagonist)) shouldBe answered("engine-a", session, Delivered.NotHandled)
        holder.heard shouldBe listOf("failed")
    }

    test("DELIVER-9 a player with several sessions is ambiguous for a single event, and a named session reaches only its engine") {
        val sessions = testScope.sessions()
        val first = DeliveryEngine.start(sessions, "engine-a")
        val second = DeliveryEngine.start(sessions, "engine-b")
        val game = sessions.player()
        val other = Session(game.protagonist, SessionId("other"))
        sessions.joined(first.engine, game)
        sessions.joined(second.engine, other)

        first.send(Said(game.protagonist, "single")) shouldBe SendResult.Ambiguous(setOf(game, other))
        first.send(Said(game.protagonist, "named"), SendTo.Connection(other)) shouldBe answered("engine-b", other, Delivered.Done)

        first.heard to second.heard shouldBe (emptyList<String>() to listOf("named"))
    }

    test("DELIVER-10 an event about a player nobody holds has no recipient") {
        val sessions = testScope.sessions()
        val sender = DeliveryEngine.start(sessions, "engine-a")

        sender.send(Said(sessions.player().protagonist, "hello")) shouldBe SendResult.Answered(emptyMap())
    }

    test("DELIVER-11 an event for a publication the engine does not run is refused there, and runs once it is applied") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        holder.publish("old")
        val send = { sender.delivery.send(Said(session.protagonist, "hello"), session.protagonist, SendTo.Single, null, "new") }

        send().await() shouldBe
            answered("engine-a", session, failed("publication_changed", "The engine does not run the requested publication."))
        holder.heard shouldBe emptyList()
        holder.publish("new")
        send().await() shouldBe answered("engine-a", session, Delivered.Done)
    }

    test("DELIVER-12 a slow rule is waited for past the first answer, and one that outlives the deadline is unknown") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        val go = CompletableDeferred<Unit>()
        holder.onSaid = { go.await() }

        val slow = sessions.store.scope.async { sender.send(Said(session.protagonist, "slow")) }
        sessions.store.advance(DeliveryEngine.TIMINGS.within / 2)
        go.complete(Unit)
        slow.await() shouldBe answered("engine-a", session, Delivered.Done)

        holder.onSaid = { CompletableDeferred<Unit>().await() }
        sender.send(Said(session.protagonist, "stuck")) shouldBe answered("engine-a", session, Delivered.Unknown)
        holder.heard shouldBe listOf("slow", "stuck")
    }

    test("DELIVER-13 the engine that runs an event knows who caused it") {
        val sessions = testScope.sessions()
        val target = sessions.player()
        val causer = sessions.player()
        val origins = mutableListOf<Any?>()
        val asks =
            verdict(Said::class, Param.Origin(optional = true)) { _, (origin) ->
                origins += origin
                pass()
            }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(asks))
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, target)
        val origin = Origin(causer, causer.protagonist.principal)

        sender.delivery.send(Said(target.protagonist, "hello"), target.protagonist, SendTo.Single, origin, null).await()

        origins shouldBe listOf(origin)
    }
}

private suspend fun TestScope.sessions(): SessionHarness = SessionHarness(KeyValueStore.Memory(this)).apply { createBucket() }

private fun answered(
    engine: String,
    session: Session,
    outcome: Delivered,
): SendResult = SendResult.Answered(mapOf(Recipient(EngineId(engine), setOf(session)) to outcome))
