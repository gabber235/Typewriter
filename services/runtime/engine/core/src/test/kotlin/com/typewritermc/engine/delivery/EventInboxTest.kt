package com.typewritermc.engine.delivery

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.events.Lineage
import com.typewritermc.engine.session.testing.HarnessEngine
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.Announced
import com.typewritermc.events.Delivered
import com.typewritermc.events.Event
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import skirout.editor.v1.event.DeliverEventRequest
import skirout.editor.v1.event.DeliverEventResponse
import skirout.editor.v1.event.DeliveredContent
import skirout.editor.v1.event.EventDelivery
import java.time.Clock
import java.util.concurrent.CountDownLatch
import kotlin.time.Duration.Companion.milliseconds
import skirout.kernel.v1.session_id.EngineId as WireEngineId

/** What an inbox answers while threads race, which virtual time cannot show. */
val EventInboxTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("INBOX-1 the same delivery again is not told it runs before the first one was admitted") {
        SessionHarness(KeyValueStore.Memory()).use { sessions ->
            val engine = sessions.engine("engine-a")
            val self = Engine(engine.id)
            val checking = CompletableDeferred<Unit>()
            val go = CountDownLatch(1)
            val admitted = mutableListOf<Event>()
            val target =
                object : EventTarget {
                    override val published = EngineContent.EMPTY

                    override fun subjectOf(event: Event): Identity {
                        checking.complete(Unit)
                        go.await()
                        return self
                    }

                    override fun raised(
                        event: Event,
                        lineage: Lineage,
                        action: Boolean,
                    ): Nothing = error("An inbox does not send.")

                    override fun deliver(
                        delivery: Delivery,
                        guard: suspend () -> Delivered.Failed?,
                    ): Deferred<Delivered> {
                        admitted += delivery.event
                        return CompletableDeferred()
                    }

                    override suspend fun awaitStored(change: Long) = Unit

                    override suspend fun idleReason(delivery: Delivery): Delivered.Failed? = null

                    override fun refused(
                        delivery: Delivery,
                        why: Delivered.Failed,
                    ) = Unit
                }
            val clock = sessions.store.clock()
            val inbox = inboxOf(engine, target, clock)
            val event = Announced(self, "hello")
            val sender = OccurrenceSource.Service("engine-b")
            val request =
                DeliverEventRequest.createDeliver(
                    delivery =
                        EventDelivery(
                            occurrence = "occurrence",
                            sender = "sender",
                            origin = null,
                            content = DeliveredContent.EventWrapper(DeliveryEngine.CODEC.encode(event)),
                            destinations = listOf(WireEngineId(value = engine.id.value)),
                            activation = engine.activation,
                            claims = emptyList(),
                            publication = null,
                            deadline = clock.instant().plusSeconds(20),
                        ),
                    waitMilliseconds = 0,
                )

            coroutineScope {
                val first = async(Dispatchers.IO) { inbox.handle(sender, request) }
                checking.await()
                val again = async(Dispatchers.IO) { inbox.handle(sender, request) }
                // Long enough for an answer that does not wait for the admission.
                delay(200.milliseconds)
                val early = again.isCompleted
                go.countDown()
                listOf(first.await(), again.await()) shouldBe List(2) { DeliverEventResponse.RUNNING }
                early shouldBe false
            }
            admitted shouldBe listOf(event)
        }
    }
}

private fun inboxOf(
    engine: HarnessEngine,
    target: EventTarget,
    clock: Clock,
): EventInbox {
    val admission = Admission(engine.keeper, target, ExposedActions(emptyList()), clock, MutableStateFlow(false))
    return EventInbox(
        EngineActivation(engine.activation),
        engine.keeper,
        DeliveryEngine.CODEC,
        target,
        admission,
        Occurrences(EngineDelivery.INBOX, clock),
    )
}
