package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.Duel
import com.typewritermc.engine.events.testing.GuardEntry
import com.typewritermc.engine.events.testing.Poke
import com.typewritermc.engine.events.testing.Shove
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.testShapes
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineStoredReads
import com.typewritermc.events.Event
import com.typewritermc.events.Param
import com.typewritermc.events.RuleAnswer
import com.typewritermc.events.RuleInput
import com.typewritermc.events.RuleProvider
import com.typewritermc.events.ruleType
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.flow.MutableStateFlow
import kotlin.reflect.typeOf
import kotlin.time.Duration

val EventBindingsTest by testSuite {
    val first = protagonist("first")
    val second = protagonist("second")
    val engine = Engine(EngineId("game"))

    test("provider evidence remains current through the engine input validation boundary") {
        val version =
            MutableStateFlow<RuleAnswer<String>>(
                RuleAnswer.Ready("first"),
            )
        val provider =
            object : RuleProvider {
                override val id = "external"
                override val inputs = emptyList<RuleInput>()
                override val result = typeOf<String>()
                override val state = version

                override suspend fun resolve(values: List<Any?>): Any = (version.value as RuleAnswer.Ready<String>).value
            }
        val plan = after(Event::class, Param.Value("value", typeOf<String>())) { _, _ -> }
        val graph = EngineGraph(engine, emptyMap(), DemandGrace(Duration.ZERO))
        val context =
            EventBindings(listOf(provider))
                .layout(plan, null)
                .contexts(null, emptySet(), engine, RunReads(EngineStoredReads(graph)))
                .single()
        var changed = false
        val result =
            graph.resolveInputs {
                val values = context.resolve()
                if (!changed) {
                    changed = true
                    version.value = RuleAnswer.Ready("second")
                }
                values
            }
        result shouldBe listOf("second")
    }

    test("independently named free keys keep every applicable combination") {
        val pair =
            object : RuleProvider {
                override val id = "pair"
                override val inputs = listOf(RuleInput("left", typeOf<Protagonist>()), RuleInput("right", typeOf<Protagonist>()))
                override val result = typeOf<String>()

                override suspend fun resolve(values: List<Any?>): Any = values.joinToString("/") { (it as Protagonist).principal.id }
            }
        val plan = after(Event::class, Param.Value("pair", typeOf<String>())) { _, _ -> }
        val layout = EventBindings(listOf(pair)).layout(plan, null)
        val stored = RunReads(EngineStoredReads(EngineGraph(engine, emptyMap(), DemandGrace(Duration.ZERO))))
        val answers = layout.contexts(null, setOf(first, second), engine, stored).map { it.resolve()!!.single() }
        answers shouldContainExactlyInAnyOrder listOf("first/first", "first/second", "second/first", "second/second")
    }

    test("an explicit identity argument supplies the nearest key to a composed provider") {
        val greeting =
            object : RuleProvider {
                override val id = "greeting"
                override val inputs = listOf(RuleInput("player", typeOf<Protagonist>()))
                override val result = typeOf<String>()

                override suspend fun resolve(values: List<Any?>): Any = (values.single() as Protagonist).principal.id
            }
        val plan =
            after(
                Duel::class,
                Param.Identity(Protagonist::class.ruleType(), role = "attacker"),
                Param.Value("greeting", typeOf<String>()),
            ) { _, _ -> }
        val layout = EventBindings(listOf(greeting)).layout(plan, testShapes.single { it.event == Duel::class })
        val stored = RunReads(EngineStoredReads(EngineGraph(engine, emptyMap(), DemandGrace(Duration.ZERO))))
        val contexts =
            layout.contexts(
                null,
                setOf(first, second),
                engine,
                stored,
                Duel(first, second),
                mapOf(
                    "attacker" to first,
                    "defender" to second,
                ),
            )
        contexts.single().resolve() shouldBe listOf(first, "first")
    }
    test("two arguments selecting the same event role share one lexical key") {
        val plan =
            after(
                Duel::class,
                Param.Identity(Protagonist::class.ruleType(), role = "attacker"),
                Param.Identity(Protagonist::class.ruleType(), role = "attacker"),
            ) { _, _ -> }
        val layout = EventBindings(emptyList()).layout(plan, testShapes.single { it.event == Duel::class })
        val stored = RunReads(EngineStoredReads(EngineGraph(engine, emptyMap(), DemandGrace(Duration.ZERO))))
        val contexts =
            layout.contexts(
                null,
                setOf(first, second),
                engine,
                stored,
                Duel(first, second),
                mapOf(
                    "attacker" to first,
                    "defender" to second,
                ),
            )
        contexts.single().resolve() shouldBe listOf(first, first)
    }

    test("a resource dependency selects the matching generic candidate and preserves its instance path") {
        val provider =
            object : RuleProvider {
                override val id = "guard-name"
                override val inputs = listOf(RuleInput("guard", typeOf<ResourceIdentity<GuardEntry<Poke>>>()))
                override val result = typeOf<String>()

                override fun peek(values: List<Any?>) = RuleAnswer.Ready(values.single().toString())

                override suspend fun resolve(values: List<Any?>): Any = values.single().toString()
            }
        val plan =
            after(
                Event::class,
                Param.Candidate(typeOf<GuardEntry<Poke>>(), name = "poke"),
                Param.Candidate(typeOf<GuardEntry<Shove>>(), name = "shove"),
                Param.Value("name", typeOf<String>()),
            ) { _, _ -> }
        val layout = EventBindings(listOf(provider)).layout(plan, null)
        val identity =
            ResourceIdentity<GuardEntry<Poke>>(
                ResourceId("guard"),
                InstancePath(listOf("instance")),
            )
        val entry = PublishedEntry(identity, GuardEntry<Poke>(), 0)
        val context =
            layout
                .contexts(
                    null,
                    emptySet(),
                    engine,
                    RunReads(EngineStoredReads(EngineGraph(engine, emptyMap(), DemandGrace(Duration.ZERO)))),
                ).single()
        val addresses = layout.addresses(mapOf(0 to entry))
        context.possible(addresses) shouldBe true
        context.resolve(addresses) shouldBe listOf(identity.toString())
    }
}
