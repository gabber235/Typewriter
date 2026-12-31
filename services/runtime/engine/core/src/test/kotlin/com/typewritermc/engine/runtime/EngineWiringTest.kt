package com.typewritermc.engine.runtime

import com.typewritermc.discovery.GENERATED_PROVIDER_INDEX_PATH
import com.typewritermc.discovery.GeneratedProviderIndex
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.engine.evidence.RealmEditorsMayInspect
import com.typewritermc.engine.live.Vigor
import com.typewritermc.engine.live.VigorShape
import com.typewritermc.engine.runtime.testing.wiredDeploymentContext
import com.typewritermc.engine.session.SessionTimings
import com.typewritermc.engine.session.testing.OnlineSet
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.EnginePart
import com.typewritermc.events.EnginePartDependencies
import com.typewritermc.events.EnginePartProvider
import com.typewritermc.events.MaintainedRule
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleLinkException
import com.typewritermc.evidence.InspectionAccess
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.OnlineSessions
import com.typewritermc.live.LiveShape
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.stored.StoredCodec
import de.infix.testBalloon.framework.core.TestConfig
import de.infix.testBalloon.framework.core.testScope
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.koin.dsl.module
import org.koin.dsl.onClose
import kotlin.reflect.KClass
import kotlin.reflect.typeOf

/** Every engine part the modules of this classpath register, as a deployment finds them in its artifacts. */
private fun registeredParts(): List<EnginePartProvider> {
    val loader = EngineWiring::class.java.classLoader
    return loader
        .getResources(GENERATED_PROVIDER_INDEX_PATH)
        .toList()
        .flatMap { index -> GeneratedProviderIndex.parse(index.readText()) }
        .filter { it.kind == GeneratedProviderKind.EnginePart }
        .map { loader.loadClass(it.providerClass).getDeclaredConstructor().newInstance() as EnginePartProvider }
}

/** An extension's rule on a live value, as KSP generates one. */
private class SameVigor : MaintainedRule<Vigor, Vigor> {
    override val id = "test.same_vigor"
    override val receiver = typeOf<Vigor>()
    override val inputs = emptyList<RuleInput>()
    override val result = typeOf<Vigor>()

    override suspend fun run(
        receiver: Vigor,
        values: List<Any?>,
    ) = receiver
}

private fun provided(
    part: EnginePart,
    vararg roles: KClass<*>,
) = object : EnginePartProvider {
    override val type = part::class
    override val binds = listOf(part::class, *roles, EnginePart::class)

    override fun create(dependencies: EnginePartDependencies) = part
}

/** The Koin of one engine deployment: engine-core's session keeping, wired with the parts its engine kind brings. */
val EngineWiringTest by testSuite(testConfig = TestConfig.testScope(isEnabled = false)) {
    val published = FormulaPublication(saidEntry("start")).content().values
    val codec = StoredCodec(published.catalog, published.bindings)

    test("an engine deployment keeps the sessions its engine kind has as the engine the loader assigned it") {
        SessionHarness(KeyValueStore.Broker.start(), SessionHarness.BROKER).use { sessions ->
            sessions.createBucket()
            val online = OnlineSet()
            val wiring =
                EngineWiring(
                    wiredDeploymentContext(sessions.store.connect()),
                    sessions.store.scope,
                    codec,
                    published.bindings,
                    module {
                        single<SessionTimings> { sessions.timings }
                        single<OnlineSessions> { online }
                    },
                )
            wiring.use {
                val session = sessions.player()

                // An attempt can reset its owner before any publication has been selected.
                wiring.stored.ownerKey(session.protagonist) shouldBe codec.encode(session.protagonist)
                online.join(session)

                sessions.store.eventually { sessions.entry(session.protagonist, session.id)?.holder == EngineId("engine") }
            }
        }
    }

    test("failed startup closes services already acquired by eager dependencies") {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        var closed = false
        val kind =
            module {
                single<OnlineSessions> { OnlineSet() } onClose { closed = it != null }
                single<SessionTimings> {
                    get<OnlineSessions>()
                    error("missing deployment settings")
                }
            }
        try {
            val failure = shouldThrow<Exception> { EngineWiring(wiredDeploymentContext(), scope, codec, published.bindings, kind) }
            generateSequence<Throwable>(failure) { it.cause }.last().message shouldBe "missing deployment settings"
            closed shouldBe true
        } finally {
            scope.cancel()
        }
    }

    test("an engine kind that brings no session timings fails at start naming them") {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            val failure =
                shouldThrow<Exception> {
                    EngineWiring(
                        wiredDeploymentContext(),
                        scope,
                        codec,
                        published.bindings,
                        module { single<OnlineSessions> { OnlineSet() } },
                    )
                }

            generateSequence<Throwable>(failure) { it.cause }.joinToString(" | ") { it.message.orEmpty() } shouldContain "SessionTimings"
        } finally {
            scope.cancel()
        }
    }

    test("one part of every engine says who may see what happens to a player") {
        registeredParts().filter { InspectionAccess::class in it.binds }.map { it.type } shouldBe listOf(RealmEditorsMayInspect::class)
    }

    test("the parts engine core and the SDK register start an engine, which takes the live rules of its extensions") {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val kind =
            module {
                single<OnlineSessions> { OnlineSet() }
                single<SessionTimings> { SessionTimings.MINECRAFT }
            }
        val rule = provided(SameVigor(), MaintainedRule::class)
        val shape = provided(VigorShape(), LiveShape::class)

        fun start(parts: List<EnginePartProvider>) = EngineWiring(wiredDeploymentContext(), scope, codec, published.bindings, kind, parts)

        try {
            start(registeredParts() + shape + rule).close()

            // Only linking the rule finds out that no live type is there for it.
            val failure = shouldThrow<Exception> { start(registeredParts() + rule) }
            val cause = generateSequence<Throwable>(failure) { it.cause }.filterIsInstance<RuleLinkException>().single()
            cause.message.orEmpty() shouldContain "test.same_vigor uses com.typewritermc.engine.live.Vigor"
        } finally {
            scope.cancel()
        }
    }
}
