package com.typewritermc.engine.delivery

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.LostReply
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.testing.BrokenProvider
import com.typewritermc.engine.events.testing.ManualTicks
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.TestChat
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Delivered
import com.typewritermc.events.EventContext
import com.typewritermc.events.EventReason
import com.typewritermc.events.Origin
import com.typewritermc.events.Param
import com.typewritermc.events.Recipient
import com.typewritermc.events.SendResult
import com.typewritermc.events.SendTo
import com.typewritermc.events.Verdict
import com.typewritermc.events.deny
import com.typewritermc.events.emit
import com.typewritermc.events.pass
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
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
import io.kotest.matchers.comparables.shouldBeLessThan
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.event.ClaimedSession
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.EventDelivery
import kotlin.reflect.typeOf
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import skirout.editor.v1.event.Session as WireSession
import skirout.kernel.v1.session_id.EngineId as WireEngineId
import skirout.kernel.v1.session_id.SessionId as WireSessionId

/** The rules of delivery between engines, on virtual time over a sessions bucket and a broker in memory. */
val DeliveryTest by testSuite {
    val never = Var.Value<Boolean, EventContext<Said>>(false)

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
                FormulaPublication(saidEntry("start", next = listOf(next)), saidEntry("one step", never), saidEntry("two step", never))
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
        val content = FormulaPublication(saidEntry("start", next = listOf("step")), saidEntry("step", never))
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
        val wire = EventWire(holder.messaging, sessions.realm)

        val answers =
            List(2) {
                wire.exchange(holder.engine.id, DeliverEventRequest.createDeliver(delivery = delivery, waitMilliseconds = 0), 1.seconds)
            }

        val invalid = failed("invalid_delivery", "The engine cannot read who the event is for.")
        answers shouldBe List(2) { Exchange.Answer(DeliverEventResponse.FinishedWrapper(invalid.toWire())) }
        holder.heard shouldBe emptyList()
    }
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
        event = DeliveryEngine.CODEC.encode(Said(protagonist("alex"), "hello")),
        destinations = listOf(WireEngineId(value = holder.engine.id.value)),
        activation = holder.engine.activation,
        claims = listOf(ClaimedSession(session = session, claim = "claim")),
        publication = null,
        deadline = KeyValueStore.Memory.START.plusSeconds(20),
        action = false,
    )
