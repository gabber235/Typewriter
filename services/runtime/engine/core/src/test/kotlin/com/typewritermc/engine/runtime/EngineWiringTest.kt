package com.typewritermc.engine.runtime

import com.typewritermc.engine.events.TickEnds
import com.typewritermc.engine.events.testing.ManualTicks
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.reason
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.events.testing.testShapes
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.runtime.testing.provided
import com.typewritermc.engine.runtime.testing.wiredDeploymentContext
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.engine.session.testing.OnlineSet
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.AfterHandler
import com.typewritermc.events.EventShape
import com.typewritermc.events.HandlerPlan
import com.typewritermc.events.HasChat
import com.typewritermc.events.Outcome
import com.typewritermc.events.Source
import com.typewritermc.events.VerdictHandler
import com.typewritermc.events.deny
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.koin.dsl.module
import skirout.editor.v1.type_catalog.PublicationId
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.seconds

/**
 * The Koin of one engine deployment: engine-core's session keeping and event runtime, wired with the parts its engine
 * kind brings and the engine parts its extensions declare.
 */
val EngineWiringTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    test("an engine deployment keeps the sessions its engine kind has as the engine the loader assigned it") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val online = OnlineSet()
            val wiring =
                EngineWiring(
                    wiredDeploymentContext(sessions.store.connect()),
                    sessions.store.scope,
                    module {
                        single<SessionTimings> { sessions.timings }
                        single<OnlineSessions> { online }
                    },
                )
            wiring.use {
                val session = sessions.player()

                online.join(session)

                sessions.store.eventually { sessions.entry(session.protagonist, session.id)?.holder == EngineId("engine") }
            }
        }
    }

    test("an engine kind that brings no session timings fails at start naming them") {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val failure =
                shouldThrow<Exception> { EngineWiring(wiredDeploymentContext(), scope, module { single<OnlineSessions> { OnlineSet() } }) }

            generateSequence<Throwable>(failure) { it.cause }.joinToString(" | ") { it.message.orEmpty() } shouldContain "SessionTimings"
        } finally {
            scope.cancel()
        }
    }

    test("an engine part's handler decides occurrences about the sessions the engine holds, even while NATS is down") {
        val pokes = plainSource(Poke::class)
        val online = OnlineSet()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        EngineWiring(
            wiredDeploymentContext(),
            scope,
            module {
                single<SessionTimings> { SessionHarness.SHORT }
                single<OnlineSessions> { online }
            },
            listOf(
                provided(pokes, listOf(Source::class)),
                provided(testShapes.single { it.event == Poke::class }, listOf(EventShape::class)),
                provided(verdict(Poke::class) { _, _ -> deny(reason("guarded")) }, listOf(VerdictHandler::class, HandlerPlan::class)),
            ),
        ).use {
            val here = protagonist("here")
            online.join(sessionOf(here))

            eventually(5.seconds) { pokes.fire(Poke(here)) shouldBe Outcome.Denied(Poke(here), reason("guarded")) }
            pokes.fire(Poke(protagonist("elsewhere"))) shouldBe null
        }
        scope.cancel()
    }

    test("what follows an occurrence runs once the engine kind's tick ends") {
        val pokes = plainSource(Poke::class)
        val online = OnlineSet()
        val ticks = ManualTicks()
        val followed = CopyOnWriteArrayList<Poke>()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        EngineWiring(
            wiredDeploymentContext(),
            scope,
            module {
                single<SessionTimings> { SessionHarness.SHORT }
                single<OnlineSessions> { online }
                single<TickEnds> { ticks }
            },
            listOf(
                provided(pokes, listOf(Source::class)),
                provided(testShapes.single { it.event == Poke::class }, listOf(EventShape::class)),
                provided(after(Poke::class) { poke, _ -> followed += poke }, listOf(AfterHandler::class, HandlerPlan::class)),
            ),
        ).use {
            val here = protagonist("here")
            online.join(sessionOf(here))
            eventually(5.seconds) { pokes.fire(Poke(here)) shouldBe Outcome.Allowed(Poke(here)) }
            followed.shouldBeEmpty()

            ticks.end()

            eventually(5.seconds) { followed shouldContainExactly listOf(Poke(here)) }
        }
        scope.cancel()
    }

    test("an engine part that needs what the engine does not provide fails at start naming both") {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val failure =
                shouldThrow<Exception> {
                    EngineWiring(
                        wiredDeploymentContext(),
                        scope,
                        module {
                            single<SessionTimings> { SessionHarness.SHORT }
                            single<OnlineSessions> { OnlineSet() }
                        },
                        listOf(provided(plainSource(Poke::class), listOf(Source::class), needs = HasChat::class)),
                    )
                }

            generateSequence<Throwable>(failure) { it.cause }.joinToString(" | ") { it.message.orEmpty() } shouldContain
                "TestSource needs HasChat"
        } finally {
            scope.cancel()
        }
    }

    test("the publication the engine runs is heard by an observer that starts late, and each one applied after") {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        EngineWiring(
            wiredDeploymentContext(),
            scope,
            module {
                single<SessionTimings> { SessionHarness.SHORT }
                single<OnlineSessions> { OnlineSet() }
            },
        ).use { engine ->
            val first = PublicationId(value = "publication:1")
            val second = PublicationId(value = "publication:2")
            engine.apply(first, FormulaPublication(saidEntry("greeting")).content())

            val applied =
                engine.application.koin
                    .get<AppliedPublication>()
                    .publication
            applied.value shouldBe first

            engine.apply(second, FormulaPublication(saidEntry("farewell")).content())
            applied.value shouldBe second
        }
        scope.cancel()
    }
}
