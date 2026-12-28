package com.typewritermc.engine.delivery

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.LostReply
import com.typewritermc.engine.delivery.testing.exposed
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.testing.BrokenProvider
import com.typewritermc.engine.events.testing.Knock
import com.typewritermc.engine.events.testing.ManualTicks
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestChat
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.live.LiveRow
import com.typewritermc.engine.live.LiveSample
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.live.Vigor
import com.typewritermc.engine.live.VigorShape
import com.typewritermc.engine.live.WriterOf
import com.typewritermc.engine.live.vigorKey
import com.typewritermc.engine.session.testing.OnlineSet
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.NotLoaded
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Delivered
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.events.Param
import com.typewritermc.events.ProtagonistLeft
import com.typewritermc.events.Recipient
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.events.Verdict
import com.typewritermc.events.deny
import com.typewritermc.events.emit
import com.typewritermc.events.pass
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.protocol.transport.generated.serviceReplyInboxPrefix
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.services.libs.communicator.transfer.TransferSide
import com.typewritermc.services.libs.communicator.transfer.TransferTooLarge
import com.typewritermc.services.libs.communicator.transfer.TransportLimits
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.MessageTransport
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportError
import com.typewritermc.services.libs.communicator.transport.TransportResult
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.comparables.shouldBeLessThan
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.event.ClaimedSession
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.DeliveredContent
import skirout.editor.v1.event.EventDelivery
import kotlin.reflect.typeOf
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import skirout.editor.v1.event.Session as WireSession
import skirout.kernel.v1.session_id.EngineId as WireEngineId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** The rules of delivery between engines, on virtual time over a sessions bucket and a broker in memory. */
val DeliveryTest by testSuite {

    test("a delivered event updates the demanded live value once even if its first reply was lost") {
        val sessions = testScope.sessions()
        val shape = VigorShape()
        val writes = mutableListOf<String>()
        val writer =
            WriterOf(shape, Said::class) { event, _ ->
                writes += event.message
                Vigor(event.protagonist, event.message.toDouble())
            }
        val denies = verdict(Said::class) { said, _ -> if (said.message == "0") deny(reason("quiet")) else pass() }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(shape, writer, denies))
        val sender = DeliveryEngine.start(sessions, "engine-b") { LostReply(it, lost = 1) }
        val session = sessions.player()
        sessions.joined(holder.engine, session)
        val graph = holder.runtime.graph
        val live = LiveValue(vigorKey(session.protagonist))
        graph.observe(live).use {
            shouldThrow<NotLoaded> { graph.read(live) }
            sessions.store.settle()
            sender.send(Said(session.protagonist, "12")) shouldBe answered("engine-a", session, Delivered.Done)
            sessions.store.settle()
            sender.send(Said(session.protagonist, "0")) shouldBe answered("engine-a", session, Delivered.Denied(reason("quiet")))
            sessions.store.settle()
            holder.heard shouldBe listOf("12")
            writes shouldBe listOf("12")
            graph.read(live) shouldBe LiveAnswer.Present(Vigor(session.protagonist, 12.0))
        }
    }

    test("a sample from an expired session cannot appear under the replacement claim") {
        val sessions = testScope.sessions()
        val holder = DeliveryEngine.start(sessions, "engine-a", ticks = ManualTicks())
        val session = sessions.player()
        sessions.joined(holder.engine, session)
        val graph = holder.runtime.graph
        val before = graph.state.claims.getValue(session)
        val key = LiveKey<Live>("session-preview", mapOf("session" to session))
        val row = LiveRow(key)
        graph.observe(row).use {
            shouldThrow<NotLoaded> { graph.read(row) }
            val answer = LiveAnswer.Present(object : Live {})
            val delayed = LiveSample(answer, graph.state.arrivals.of(key.identities.values))
            holder.engine.buckets.unreachable = true
            sessions.store.advance(sessions.timings.lease.ttl * 2)
            holder.engine.buckets.unreachable = false
            sessions.store.advance(sessions.timings.lease.refresh)
            val after = graph.state.claims.getValue(session)
            (after.id == before.id) shouldBe false
            after.claimed shouldBe before.claimed
            graph.writeLive(mapOf(key to delayed))
            shouldThrow<NotLoaded> { graph.read(row) }
            graph.writeLive(mapOf(key to LiveSample(answer, graph.state.arrivals.of(key.identities.values))))
            graph.read(row) shouldBe answer
        }
    }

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

    test("DELIVER-10 nobody holding the player is told apart from not knowing in time who does") {
        val sessions = testScope.sessions()
        val sender = DeliveryEngine.start(sessions, "engine-a")
        val nobody = sessions.player()

        sender.send(Said(nobody.protagonist, "hello")) shouldBe SendResult.NotHandled
        sender.send(Said(nobody.protagonist, "hello"), SendTo.Connection(nobody)) shouldBe SendResult.NotHandled

        sender.engine.buckets.unreachable = true
        sender.send(Said(sessions.player().protagonist, "hello")) shouldBe
            refused("holders_unknown", "Nobody could tell in time which engine holds the subject.")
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

    test("DELIVER-14 an event whose deadline passed before a rule could start runs nowhere") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val ticks = ManualTicks()
        val holder = DeliveryEngine.start(sessions, "engine-a", ticks = ticks)
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        val now = { sessions.store.clock().instant() }
        val self = Engine(holder.engine.id)

        val late = holder.delivery.send(Announced(self, "late"), self, SendTo.Single, null, null, now().minusSeconds(1))
        val queued = holder.delivery.send(Announced(self, "queued"), self, SendTo.Single, null, null, now().plusSeconds(5))
        val remote =
            sender.delivery.send(
                Said(session.protagonist, "remote"),
                session.protagonist,
                SendTo.Single,
                null,
                null,
                now().plusSeconds(5),
            )
        sessions.store.advance(6.seconds)
        ticks.end()
        sessions.store.settle()

        late.await() shouldBe refused("expired", "The event was sent too late to run.")
        queued.await() shouldBe SendResult.Answered(mapOf(Recipient(self.id, emptySet()) to Delivered.Unknown))
        remote.await() shouldBe answered("engine-a", session, Delivered.Unknown)
        holder.heard shouldBe emptyList()
    }

    test("DELIVER-15 a send cancelled before it started does not hold up the next one") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        val send = { message: String ->
            sender.delivery.send(Said(session.protagonist, message), session.protagonist, SendTo.Single, null, null)
        }

        send("cancelled").cancel()

        send("next").await() shouldBe answered("engine-a", session, Delivered.Done)
        holder.heard shouldBe listOf("next")
    }

    test("DELIVER-16 a rule that throws, cannot get its inputs or runs out of time failed, though the event passes it") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val decides =
            verdict(Said::class) { said, _ ->
                when (said.message) {
                    "throws", "denied as well" -> error("broken rule")
                    "never answers" -> CompletableDeferred<Verdict>().await()
                    else -> pass()
                }
            }
        val denies = verdict(Said::class) { said, _ -> if (said.message == "denied as well") deny(reason("quiet")) else pass() }
        val unresolved = verdict(Poke::class, Param.Value("chat", typeOf<TestChat>())) { _, _ -> pass() }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(decides, denies, unresolved, BrokenProvider()))
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        val broken = answered("engine-a", session, failed("rule_failed", "A rule failed on the event."))

        sender.send(Said(session.protagonist, "throws")) shouldBe broken
        sender.send(Said(session.protagonist, "never answers")) shouldBe broken
        holder.send(Poke(session.protagonist)) shouldBe broken
        sender.send(Said(session.protagonist, "denied as well")) shouldBe
            answered("engine-a", session, Delivered.Denied(reason("quiet")))
        // The pass still let the rules after it run.
        holder.heard shouldBe listOf("throws", "never answers")
    }

    test("DELIVER-17 the run an engine is in now is asked for, whatever its earlier run left with a later connection") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val stale = Session(session.protagonist, SessionId("stale"))
        val start = sessions.store.clock().instant()
        val before = DeliveryEngine.start(sessions, "engine-a", mapOf(stale to start.plusSeconds(60)))
        sessions.store.eventually { sessions.entry(stale.protagonist, stale.id) != null }
        before.close()
        val now = DeliveryEngine.start(sessions, "engine-a", mapOf(session to start))
        sessions.store.eventually { sessions.entry(session.protagonist, session.id) != null }
        val sender = DeliveryEngine.start(sessions, "engine-b")

        sender.send(Said(session.protagonist, "hello"), SendTo.Every) shouldBe answered("engine-a", session, Delivered.Done)

        now.heard shouldBe listOf("hello")
        before.heard shouldBe emptyList()
    }

    test("DELIVER-18 an emitted event runs once on every engine that holds its player, and so does what its rules emit") {
        val sessions = testScope.sessions()
        val first = DeliveryEngine.start(sessions, "engine-a")
        val second = DeliveryEngine.start(sessions, "engine-b")
        val third = DeliveryEngine.start(sessions, "engine-c")
        val session = sessions.player()
        sessions.joined(first.engine, session)
        sessions.joined(second.engine, Session(session.protagonist, SessionId("other")))
        listOf(first, second).forEach { engine -> engine.onSaid = { if (it.message == "hello") emit(it.copy(message = "echo")) } }

        first.runtime.emit(Said(session.protagonist, "hello"))
        sessions.store.advance(2.seconds)

        listOf(first, second, third).map { it.heard } shouldBe listOf(listOf("hello", "echo"), listOf("hello", "echo"), emptyList())
    }

    test("DELIVER-19 an event about another engine runs there and not where it was emitted") {
        val sessions = testScope.sessions()
        val here = DeliveryEngine.start(sessions, "engine-a")
        val there = DeliveryEngine.start(sessions, "engine-b")

        here.runtime.emit(Announced(Engine(there.engine.id), "there"))
        here.runtime.emit(Announced(Engine(here.engine.id), "here"))
        sessions.store.advance(1.seconds)

        here.heard to there.heard shouldBe (listOf("here") to listOf("there"))
    }

    test("DELIVER-20 what a delivered event's rules emit is still caused by who caused the event") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val origins = mutableListOf<Any?>()
        val asks =
            verdict(Poke::class, Param.Origin(optional = true)) { _, (origin) ->
                origins += origin
                pass()
            }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(asks))
        sessions.joined(holder.engine, session)
        holder.onSaid = { emit(Poke(session.protagonist)) }
        val origin = Origin(session, session.protagonist.principal)

        holder.delivery.send(Said(session.protagonist, "hello"), session.protagonist, SendTo.Single, origin, null).await()
        holder.runtime.emit(Poke(session.protagonist))
        sessions.store.settle()

        origins shouldBe listOf(origin, null)
    }

    test("DELIVER-21 a rule that waited while its publication was replaced never goes on with the new one") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val steps = StepsReached()
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(Event_startHandler(), steps.handler))
        sessions.joined(holder.engine, session)
        val publish = { id: String, next: String ->
            holder.runtime.publish(
                FormulaPublication(saidEntry("start", next = listOf(next)), stepEntry("one step"), stepEntry("two step"))
                    .content(publication = id),
            )
        }
        publish("one", "one step")
        val waiting = CompletableDeferred<Unit>()
        val go = CompletableDeferred<Unit>()
        holder.onSaid = {
            waiting.complete(Unit)
            go.await()
        }
        val send = { publication: String? ->
            holder.delivery.send(Said(session.protagonist, "hello"), session.protagonist, SendTo.Single, null, publication)
        }

        val pinned = send("one")
        val live = send(null)
        waiting.await()
        publish("two", "two step")
        go.complete(Unit)

        pinned.await() shouldBe
            answered(
                "engine-a",
                session,
                failed(
                    "publication_replaced",
                    "Another publication replaced the event's while its rules ran. Some may have had an effect.",
                ),
            )
        live.await() shouldBe answered("engine-a", session, Delivered.Done)
        sessions.store.settle()
        // Only the event for no publication went on, reading what is applied now.
        steps.names shouldBe listOf("two step")
    }

    test("DELIVER-22 what a rule starts for a requested publication is not run by another one") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val elsewhere = sessions.player()
        val pokes = mutableListOf<Int>()
        val steps = StepsReached()
        val ticks = ManualTicks()
        val counts = after(Poke::class) { poke, _ -> pokes += poke.strength }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(Event_startHandler(), steps.handler, counts), ticks = ticks)
        val other = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        sessions.joined(other.engine, elsewhere)
        other.publish("two")
        val content = FormulaPublication(saidEntry("start", next = listOf("step")), stepEntry("step"))
        holder.runtime.publish(content.content(publication = "one"))
        lateinit var sent: SendResult
        holder.onSaid = {
            emit(Poke(session.protagonist))
            sent = com.typewritermc.events.send(Said(elsewhere.protagonist, "on"))
        }

        val result = holder.delivery.send(Said(session.protagonist, "hello"), session.protagonist, SendTo.Single, null, "one")
        sessions.store.settle()
        ticks.end()
        result.await() shouldBe answered("engine-a", session, Delivered.Done)
        holder.runtime.publish(content.content(publication = "two"))
        ticks.end()
        sessions.store.settle()

        sent shouldBe answered("engine-b", elsewhere, failed("publication_changed", "The engine does not run the requested publication."))
        other.heard shouldBe emptyList()
        pokes shouldBe emptyList()
        steps.names shouldBe emptyList()
    }

    test("DELIVER-23 a session that is not of the event's subject is refused before anything is sent") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        val refusal = refused("wrong_target", "The named session is not one of the event's subject.")

        sender.send(Announced(Engine(holder.engine.id), "engine"), SendTo.Connection(session)) shouldBe refusal
        sender.send(Announced(Engine(sender.engine.id), "engine"), SendTo.Connection(session)) shouldBe refusal
        sender.send(Said(sessions.player().protagonist, "other"), SendTo.Connection(session)) shouldBe refusal

        holder.heard + sender.heard shouldBe emptyList()
    }

    test("DELIVER-24 an event too large to send fails at once, while a reply too large to return leaves its outcome unknown") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val sender = DeliveryEngine.start(sessions, "engine-b")
        val unanswered =
            DeliveryEngine.start(sessions, "engine-c") { transport ->
                Answering(transport) { TransportResult.Failure(TransportError.Failure(TransferTooLarge(2, 1, TransferSide.REPLY))) }
            }
        sessions.joined(holder.engine, session)
        val before = sessions.store.clock().instant()

        sender.send(Said(session.protagonist, "x".repeat(600 * 1024))) shouldBe
            answered("engine-a", session, failed("undeliverable_event", "The event cannot be carried to another engine."))
        java.time.Duration.between(before, sessions.store.clock().instant()) shouldBeLessThan java.time.Duration.ofSeconds(1)
        unanswered.send(Said(session.protagonist, "hello")) shouldBe answered("engine-a", session, Delivered.Unknown)

        holder.heard shouldBe emptyList()
    }

    test("DELIVER-25 a send waiting to try again is work, and ends without another try once its deployment quiesces") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        var reachable = false
        val sender =
            DeliveryEngine.start(sessions, "engine-b") { transport ->
                Answering(transport) { if (reachable) null else TransportResult.Failure(TransportError.NoResponders()) }
            }
        sessions.joined(holder.engine, session)
        val send = { to: Session -> sender.delivery.send(Said(to.protagonist, "hello"), to.protagonist, SendTo.Single, null, null) }
        val retrying = send(session)
        sessions.store.advance(1.seconds)
        sender.engine.buckets.unreachable = true
        val cold = send(sessions.player())
        sessions.store.advance(1.seconds)
        sender.work.items.count { it.name.startsWith("send ") } shouldBe 2

        sender.quiesce()
        sessions.store.settle()

        sender.work.items.filter { it.name.startsWith("send ") } shouldBe emptyList()
        retrying.await() shouldBe answered("engine-a", session, failed("engine_stopping", "The engine is stopping."))
        cold.await() shouldBe refused("engine_stopping", "The engine is stopping.")
        reachable = true
        sessions.store.advance(5.seconds)
        holder.heard shouldBe emptyList()

        sender.engine.buckets.unreachable = false
        sender.activate()
        sessions.store.settle()
        send(session).await() shouldBe answered("engine-a", session, Delivered.Done)
    }

    test("DELIVER-26 a delivery with an unreadable session has a result, and the same one when it is sent again") {
        val sessions = testScope.sessions()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        sessions.store.settle()
        val delivery = delivery(holder, sessions.player().toWire().copy(id = WireSessionId(value = " ")))
        val wire = EventWire(holder.messaging, sessions.realm, DeliveryEngine.serviceOf("engine-a"))

        val answers =
            List(2) {
                val request = DeliverEventRequest.createDeliver(delivery = delivery, waitMilliseconds = 0)
                wire.exchange(holder.engine.id, action = false, request, 1.seconds)
            }

        val invalid = failed("invalid_delivery", "The engine cannot read who the event is for.")
        answers shouldBe List(2) { Exchange.Answer(DeliverEventResponse.FinishedWrapper(invalid.toWire())) }
        holder.heard shouldBe emptyList()
    }

    test("the inbox rejects unbounded identifiers before it records or admits a delivery") {
        val sessions = testScope.sessions()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        val player = sessions.player()
        sessions.joined(holder.engine, player)
        val wire = EventWire(holder.messaging, sessions.realm, DeliveryEngine.serviceOf("engine-a"))
        val claim =
            holder.engine.keeper.claims
                .getValue(player)
                .id
        val base =
            delivery(holder, player.toWire()).copy(
                content = DeliveredContent.EventWrapper(DeliveryEngine.CODEC.encode(Said(player.protagonist, "hello"))),
                claims = listOf(ClaimedSession(session = player.toWire(), claim = claim)),
            )
        val large = "x".repeat(200_000)
        val invalid = failed("invalid_delivery", "The engine cannot read the delivery identifiers.")

        listOf(base.copy(sender = large), base.copy(occurrence = large), base.copy(publication = large)).forEach {
            val request = DeliverEventRequest.createDeliver(delivery = it, waitMilliseconds = 0)
            wire.exchange(holder.engine.id, action = false, request, 1.seconds) shouldBe
                Exchange.Answer(DeliverEventResponse.FinishedWrapper(invalid.toWire()))
        }
        holder.heard shouldBe emptyList()
    }

    test("DELIVER-27 an event queued for a connection never runs on the one that replaced it, nor asks permission for it") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val other = sessions.player()
        val ticks = ManualTicks()
        val asked = mutableListOf<String>()
        val permits = exposed(Said::class) { said, _ -> asked.add(said.message) }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(permits), ticks = ticks)
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        sessions.joined(holder.engine, other)
        val replaced =
            listOf(holder, sender).flatMap { from ->
                listOf(false, true).map { action -> from.sendTo(session, "${from.engine.id.value} $action", action) }
            }
        val unrelated = listOf(holder, sender).map { it.sendTo(other, "other", action = true) }
        sessions.store.settle()
        holder.work.items.count { it.name == "chain Said" } shouldBe 6

        sessions.replaced(holder, session)
        ticks.end()

        replaced.awaitAll() shouldBe List(4) { answered("engine-a", session, MOVED) }
        unrelated.awaitAll() shouldBe List(2) { answered("engine-a", other, Delivered.Done) }
        holder.heard shouldBe listOf("other", "other")
        asked shouldBe listOf("other", "other")
    }

    test("DELIVER-28 a connection replaced while permission is asked gets nothing of the event, though it was permitted") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val other = sessions.player()
        val answer = CompletableDeferred<Boolean>()
        var asked = 0
        val permits =
            exposed(Said::class) { _, _ ->
                asked++
                answer.await()
            }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(permits))
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        sessions.joined(holder.engine, other)
        val replaced = listOf(holder, sender).map { it.sendTo(session, "replaced", action = true) }
        val unrelated = sender.sendTo(other, "other", action = true)
        sessions.store.settle()
        asked shouldBe 3

        sessions.replaced(holder, session)
        answer.complete(true)

        replaced.awaitAll() shouldBe List(2) { answered("engine-a", session, MOVED) }
        unrelated.await() shouldBe answered("engine-a", other, Delivered.Done)
        holder.heard shouldBe listOf("other")
        asked shouldBe 3
    }

    test("DELIVER-29 a finished action sent again after its connection was replaced gets its result without running again") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        var asked = 0
        val permits = exposed(Said::class) { _, _ -> ++asked > 0 }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(permits))
        sessions.joined(holder.engine, session)
        val claim =
            holder.engine.keeper.claims
                .getValue(session)
                .id
        val delivery =
            delivery(holder, session.toWire()).copy(
                content = DeliveredContent.EventWrapper(DeliveryEngine.CODEC.encode(Said(session.protagonist, "hello"))),
                claims = listOf(ClaimedSession(session = session.toWire(), claim = claim)),
                origin = session.toWire(),
            )
        val wire = EventWire(holder.messaging, sessions.realm, "realm-host")
        val request = DeliverEventRequest.createDeliver(delivery = delivery, waitMilliseconds = 500)
        val send = suspend { wire.exchange(holder.engine.id, action = true, request, 1.seconds) }
        val done = Exchange.Answer(DeliverEventResponse.FinishedWrapper(Delivered.Done.toWire()))

        send() shouldBe done
        sessions.replaced(holder, session)
        send() shouldBe done

        holder.heard shouldBe listOf("hello")
        asked shouldBe 1
    }

    test("DELIVER-30 a session that moves after an emitted event ran for it does not get the event or its follow up again") {
        val sessions = testScope.sessions()
        val first = DeliveryEngine.start(sessions, "engine-a")
        val second = DeliveryEngine.start(sessions, "engine-b")
        val third = DeliveryEngine.start(sessions, "engine-c")
        val session = sessions.player()
        sessions.joined(first.engine, session)
        sessions.joined(second.engine, Session(session.protagonist, SessionId("other")))
        val engines = listOf(first, second, third)
        engines.forEach { engine -> engine.onSaid = { if (it.message == "hello") emit(it.copy(message = "echo")) } }
        // The event runs on the first engine before that one can tell who else holds the player.
        first.engine.buckets.unreachable = true
        first.runtime.emit(Said(session.protagonist, "hello"))
        sessions.store.settle()
        first.heard shouldBe listOf("hello", "echo")

        first.engine.online.quit(session)
        sessions.joined(third.engine, session)
        first.engine.buckets.unreachable = false
        sessions.store.advance(5.seconds)

        engines.map { it.heard } shouldBe listOf(listOf("hello", "echo"), listOf("hello", "echo"), emptyList())
    }

    test("DELIVER-31 a session that moves while the rules of an event run is not followed by what they emit after it") {
        val sessions = testScope.sessions()
        val first = DeliveryEngine.start(sessions, "engine-a")
        val second = DeliveryEngine.start(sessions, "engine-b")
        val third = DeliveryEngine.start(sessions, "engine-c")
        val session = sessions.player()
        val moving = Session(session.protagonist, SessionId("other"))
        sessions.joined(first.engine, session)
        sessions.joined(second.engine, moving)
        val moved = CompletableDeferred<Unit>()
        listOf(first, second, third).forEach { engine ->
            engine.onSaid = {
                if (it.message == "hello") {
                    moved.await()
                    emit(it.copy(message = "echo"))
                }
            }
        }

        first.runtime.emit(Said(session.protagonist, "hello"))
        sessions.store.eventually { second.heard == listOf("hello") }
        sessions.joined(third.engine, moving)
        second.engine.online.quit(moving)
        moved.complete(Unit)
        sessions.store.advance(5.seconds)

        listOf(first, second, third).map { it.heard } shouldBe listOf(listOf("hello", "echo"), listOf("hello"), emptyList())
    }

    test("DELIVER-32 an emitted event waiting for its tick runs only for the connections it was emitted for") {
        val sessions = testScope.sessions()
        val ticks = ManualTicks()
        val knocked = mutableListOf<Session>()
        val knocks = after(Knock::class) { knock, _ -> knocked += knock.session }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(knocks), ticks = ticks)
        val elsewhere = DeliveryEngine.start(sessions, "engine-b", parts = listOf(knocks))
        val (quits, reconnects, moves, stays) = List(4) { sessions.player() }
        listOf(quits, reconnects, moves, stays).forEach { sessions.joined(holder.engine, it) }

        mapOf("quits" to quits, "reconnects" to reconnects, "moves" to moves, "stays" to stays).forEach { (message, session) ->
            holder.runtime.emit(Said(session.protagonist, message))
            holder.runtime.emit(Knock(session))
        }
        holder.runtime.emit(Announced(Engine(holder.engine.id), "engine"))
        sessions.store.settle()
        holder.engine.online.quit(quits)
        sessions.replaced(holder, reconnects)
        sessions.joined(elsewhere.engine, moves)
        holder.engine.online.quit(moves)
        ticks.end()
        sessions.store.advance(5.seconds)

        holder.heard shouldBe listOf("stays", "engine")
        elsewhere.heard shouldBe emptyList()
        knocked shouldBe listOf(stays)
    }

    test("DELIVER-33 a rule that waited while its player reconnected reaches the new connection with nothing it does next") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val other = sessions.player()
        val knocked = mutableListOf<Session>()
        val holder =
            DeliveryEngine.start(sessions, "engine-a", parts = listOf(after(Knock::class) { knock, _ -> knocked += knock.session }))
        val sender = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(holder.engine, session)
        sessions.joined(holder.engine, other)
        val reconnected = CompletableDeferred<Unit>()
        val sent = mutableListOf<SendResult>()
        holder.onSaid = {
            if (it.message == "local" || it.message == "remote") {
                reconnected.await()
                emit(Said(session.protagonist, "emitted"))
                emit(Knock(session))
                emit(Said(other.protagonist, "other"))
                sent += com.typewritermc.events.send(Said(session.protagonist, "sent"))
            }
        }
        holder.runtime.emit(Said(session.protagonist, "local"))
        val remote = sender.sendTo(session, "remote", action = false)
        sessions.store.settle()
        holder.heard shouldBe listOf("local", "remote")

        sessions.replaced(holder, session)
        reconnected.complete(Unit)
        sessions.store.advance(5.seconds)

        // What already ran is not taken back.
        remote.await() shouldBe answered("engine-a", session, Delivered.Done)
        holder.heard shouldBe listOf("local", "remote", "other", "other")
        knocked shouldBe emptyList()
        sent shouldBe List(2) { SendResult.Refused(MOVED.reason) }
    }

    test("DELIVER-34 a link fired before its player reconnected starts nothing, while the same link fired after it does") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val ticks = ManualTicks()
        val steps = StepsReached()
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(Event_startHandler(), steps.handler), ticks = ticks)
        sessions.joined(holder.engine, session)
        holder.runtime.publish(FormulaPublication(saidEntry("start", next = listOf("step")), stepEntry("step")).content())
        val say =
            suspend {
                holder.runtime.emit(Said(session.protagonist, "hello"))
                ticks.end()
                sessions.store.settle()
                // The event ran and fired its link, which waits for the next tick.
                holder.work.items.count { it.name == "chain step" } shouldBe 1
            }

        say()
        sessions.replaced(holder, session)
        ticks.end()
        sessions.store.settle()
        steps.names shouldBe emptyList()

        say()
        ticks.end()
        sessions.store.settle()
        steps.names shouldBe listOf("step")
    }

    test("DELIVER-35 what a player's leave starts about them still runs on the engine they left, also when they are back") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val ticks = ManualTicks()
        val cleanup = after(ProtagonistLeft::class) { left, _ -> emit(Said(left.protagonist, "cleanup")) }
        val holder = DeliveryEngine.start(sessions, "engine-a", parts = listOf(cleanup), ticks = ticks)
        sessions.joined(holder.engine, session)
        sessions.store.settle()

        holder.engine.online.quit(session)
        sessions.store.advance(3.seconds)
        ticks.end()
        sessions.store.settle()
        sessions.joined(holder.engine, session)
        ticks.end()
        sessions.store.settle()

        holder.heard shouldBe listOf("cleanup")
    }

    test("DELIVER-36 rules on two engines that emit about somebody else are two events, and one chosen target gives one") {
        val sessions = testScope.sessions()
        val first = DeliveryEngine.start(sessions, "engine-a")
        val second = DeliveryEngine.start(sessions, "engine-b")
        val third = DeliveryEngine.start(sessions, "engine-c")
        val session = sessions.player()
        val told = sessions.player()
        sessions.joined(first.engine, session)
        sessions.joined(second.engine, Session(session.protagonist, SessionId("other")))
        sessions.joined(third.engine, told)
        listOf(first, second).forEach { engine -> engine.onSaid = { emit(Said(told.protagonist, "told by ${it.message}")) } }

        first.runtime.emit(Said(session.protagonist, "everyone"))
        sessions.store.advance(2.seconds)
        third.heard shouldBe listOf("told by everyone", "told by everyone")

        first.sendTo(session, "one", action = false).await()
        sessions.store.advance(2.seconds)
        third.heard shouldBe listOf("told by everyone", "told by everyone", "told by one")
    }

    test("DELIVER-37 an event for several sessions of one engine is refused as a whole when one of them was replaced") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val both = setOf(session, Session(session.protagonist, SessionId("other")))
        val ticks = ManualTicks()
        val holder = DeliveryEngine.start(sessions, "engine-a", ticks = ticks)
        val sender = DeliveryEngine.start(sessions, "engine-b")
        both.forEach { sessions.joined(holder.engine, it) }
        val sent = sender.delivery.send(Said(session.protagonist, "hello"), session.protagonist, SendTo.Every, null, null)
        sessions.store.settle()

        sessions.replaced(holder, session)
        ticks.end()

        sent.await() shouldBe SendResult.Answered(mapOf(Recipient(holder.engine.id, both) to MOVED))
        holder.heard shouldBe emptyList()
    }

    test("DELIVER-38 a player who reconnects at the moment a rule emits about them gets nothing on the new connection") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        sessions.joined(holder.engine, session)
        val claim = {
            holder.engine.keeper.claims
                .getValue(session)
                .id
        }
        val before = claim()
        holder.onSaid = {
            if (it.message == "hello") {
                holder.holding.afterNextRead = { holder.engine.online.reconnect(session) }
                emit(it.copy(message = "echo"))
            }
        }

        holder.sendTo(session, "hello", action = false).await()
        sessions.store.settle()

        (claim() == before) shouldBe false
        holder.heard shouldBe listOf("hello")
    }

    test("DELIVER-39 what a rule emits goes to no other engine when its own connection is gone before the others are known") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val first = DeliveryEngine.start(sessions, "engine-a")
        val second = DeliveryEngine.start(sessions, "engine-b")
        sessions.joined(first.engine, session)
        sessions.joined(second.engine, Session(session.protagonist, SessionId("other")))
        first.onSaid = { if (it.message == "hello") emit(it.copy(message = "echo")) }
        // The first engine runs the rule before it can tell who else holds the player.
        first.engine.buckets.unreachable = true
        second.sendTo(session, "hello", action = false).await() shouldBe answered("engine-a", session, Delivered.Done)
        sessions.store.settle()
        first.heard shouldBe listOf("hello", "echo")

        first.engine.online.reconnect(session)
        first.engine.buckets.unreachable = false
        sessions.store.advance(5.seconds)

        second.heard shouldBe emptyList()
    }

    test("DELIVER-40 a service that names the run and occurrence of another one gets neither its result nor in its way") {
        val sessions = testScope.sessions()
        val session = sessions.player()
        val holder = DeliveryEngine.start(sessions, "engine-a")
        sessions.joined(holder.engine, session)
        val claim =
            holder.engine.keeper.claims
                .getValue(session)
                .id
        val said = { message: String ->
            delivery(holder, session.toWire()).copy(
                content = DeliveredContent.EventWrapper(DeliveryEngine.CODEC.encode(Said(session.protagonist, message))),
                claims = listOf(ClaimedSession(session = session.toWire(), claim = claim)),
            )
        }
        val send: suspend (String, String) -> Exchange = { service, message ->
            val messaging = MutableStateFlow(sessions.messaging("${serviceReplyInboxPrefix(service)}."))
            val request = DeliverEventRequest.createDeliver(delivery = said(message), waitMilliseconds = 500)
            EventWire(messaging, sessions.realm, service).exchange(holder.engine.id, action = false, request, 1.seconds)
        }

        val answers = listOf(send("engine-b", "hello"), send("engine-b", "hello"), send("engine-c", "hello"), send("engine-d", "other"))

        answers shouldBe List(4) { Exchange.Answer(DeliverEventResponse.FinishedWrapper(Delivered.Done.toWire())) }
        holder.heard shouldBe listOf("hello", "hello", "other")
    }
}

/** Sends a line [message] to exactly [session], as its own user asks for it when it is an [action]. */
private fun DeliveryEngine.sendTo(
    session: Session,
    message: String,
    action: Boolean,
): Deferred<SendResult> =
    delivery.send(
        Said(session.protagonist, message),
        session.protagonist,
        SendTo.Connection(session),
        Origin(session, session.protagonist.principal),
        publication = null,
        action = action,
    )

/** [session] leaves and is back at once, which is another connection. */
private fun OnlineSet.reconnect(session: Session) {
    quit(session)
    join(session)
}

/** [session] leaves [holder] and connects to it again, which is another connection with a claim of its own. */
private suspend fun SessionHarness.replaced(
    holder: DeliveryEngine,
    session: Session,
) {
    val claim = {
        holder.engine.keeper.claims[session]
            ?.id
    }
    val before = claim()
    holder.engine.online.quit(session)
    joined(holder.engine, session)
    store.eventually { claim().let { it != null && it != before } }
}

private suspend fun TestScope.sessions(): SessionHarness = SessionHarness(KeyValueStore.Memory(this)).apply { createBucket() }

private fun answered(
    engine: String,
    session: Session,
    outcome: Delivered,
): SendResult = SendResult.Answered(mapOf(Recipient(EngineId(engine), setOf(session)) to outcome))

private fun refused(
    code: String,
    message: String,
): SendResult = SendResult.Refused(EventReason(code, message))

/** Gives each request what [answer] says without sending it, or sends it when that is null. */
private class Answering(
    private val transport: MessageTransport,
    private val answer: () -> TransportResult<InboundMessage>?,
) : MessageTransport by transport {
    override suspend fun request(
        message: OutboundMessage,
        timeout: Duration,
        limits: TransportLimits?,
    ): TransportResult<InboundMessage> = answer() ?: transport.request(message, timeout, limits)
}

/** A delivery to [holder] for [session], as an engine that saw it there sends one. */
private fun delivery(
    holder: DeliveryEngine,
    session: WireSession,
): EventDelivery =
    EventDelivery(
        occurrence = "occurrence",
        sender = "sender",
        origin = null,
        content = DeliveredContent.EventWrapper(DeliveryEngine.CODEC.encode(Said(protagonist("alex"), "hello"))),
        destinations = listOf(WireEngineId(value = holder.engine.id.value)),
        activation = holder.engine.activation,
        claims = listOf(ClaimedSession(session = session, claim = "claim")),
        publication = null,
        deadline = KeyValueStore.Memory.START.plusSeconds(20),
        causedBy = null,
    )
