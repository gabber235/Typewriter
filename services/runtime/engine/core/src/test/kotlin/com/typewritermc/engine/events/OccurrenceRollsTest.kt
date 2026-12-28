package com.typewritermc.engine.events

import com.typewritermc.engine.delivery.testing.DeliveryEngine
import com.typewritermc.engine.delivery.testing.shared
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.originOf
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.session.testing.SessionHarness
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.StepEntry
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.fillingIn
import com.typewritermc.engine.values.testing.fixtureFormulas
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.link
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.evidence.OccurrenceId
import com.typewritermc.evidence.OccurrenceSource
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionId
import com.typewritermc.live.liveReader
import com.typewritermc.services.libs.communicator.testing.KeyValueStore
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.seconds

/** What an engine rolls: the same for one event or chain however often it is read, and again for the next. */
val OccurrenceRollsTest by testSuite {
    val alex = protagonist("alex")
    val steve = protagonist("steve")
    val coin = Var.Computed<Boolean, EventContext<Said>>(formula("chance(0.5)"))
    // Enough coins that two events never land them all alike.
    val coins = List(32) { "coin $it" }

    @Suppress("UNCHECKED_CAST")
    suspend fun List<Any?>.rolled() = (single() as Candidate<EventEntry<Event>>).let { it.entry.name to it.condition() }

    /** A step named [id] with a coin on a link of its own, which leads nowhere, after its links to [next]. */
    fun rollingStep(
        id: String,
        next: List<String> = emptyList(),
    ) = stepEntry(id, triggers = links(next) + link("nowhere", Var.Computed(formula("chance(0.5)"))))

    /** What the coin of this step gives, and what the step draws itself. */
    suspend fun Triggered<StepEntry>.rolls() = triggers().last().condition() to random().nextLong()

    test("an entry rolls the same for every rule on one event, and again for the next") {
        val said = plainSource(Said::class)
        val decided = CopyOnWriteArrayList<Pair<String, Boolean>>()
        val followed = CopyOnWriteArrayList<Pair<String, Boolean>>()
        val candidate = Param.Candidate(EventEntry::class.ruleType(), ofEvent = true)
        EventHarness(
            said,
            verdict(Said::class, candidate) { _, values -> pass().also { decided += values.rolled() } },
            after(Said::class, candidate) { _, values -> followed += values.rolled() },
        ).use { events ->
            events.publish(FormulaPublication(*coins.map { saidEntry(it, coin) }.toTypedArray()).content())

            suspend fun occur(): Map<String, Boolean> {
                decided.clear()
                followed.clear()
                said.fire(Said(alex, "hello"), originOf(alex))
                events.tick()
                followed.toMap() shouldBe decided.toMap()
                return decided.toMap()
            }
            occur() shouldNotBe occur()
        }
    }

    test("a chain rolls the same at one place however often it passes there, and another chain rolls again") {
        val said = plainSource(Said::class)
        val passes = CopyOnWriteArrayList<Pair<Boolean, Long>>()
        val reached =
            StepsReached { step ->
                passes += step.rolls()
                if (passes.size % PASSES != 0) step.complete()
            }
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            val loop = rollingStep("loop", next = listOf("loop"))
            events.publish(FormulaPublication(saidEntry("start", next = listOf("loop")), loop).content())

            val chains =
                List(16) {
                    passes.clear()
                    said.fire(Said(alex, "hello"), originOf(alex))
                    repeat(PASSES + 2) { events.tick() }
                    passes.toList()
                }

            chains.forEach { chain -> chain.map { it.first }.toSet() shouldHaveSize 1 }
            chains.map { it.first().first }.toSet() shouldHaveSize 2
            // What an entry draws itself is drawn anew on each pass, so a loop can end by chance.
            chains.flatten().map { it.second }.toSet() shouldHaveSize chains.flatten().size
        }
    }

    test("a link started several times at once rolls apart for each start") {
        val said = plainSource(Said::class)
        val rolled = CopyOnWriteArrayList<Pair<Boolean, Long>>()
        val reached = StepsReached { step -> rolled += step.rolls() }
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = List(32) { "reward" }), rollingStep("reward")).content())
            said.fire(Said(alex, "hello"), originOf(alex))
            repeat(2) { events.tick() }

            rolled shouldHaveSize 32
            rolled.map { it.first }.toSet() shouldHaveSize 2
            rolled.map { it.second }.toSet() shouldHaveSize 32
        }
    }

    test("equal starts of two events in one tick still run once") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("reward")), stepEntry("reward")).content())
            repeat(2) { said.fire(Said(alex, "hello"), originOf(alex)) }
            repeat(2) { events.tick() }

            reached.names shouldContainExactly listOf("reward")
        }
    }

    test("starts that bring along what different entries produced each run, also for one event in one tick") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            val starts = listOf("first", "second").map { saidEntry(it, next = listOf("reward")) }
            events.publish(FormulaPublication(*starts.toTypedArray(), stepEntry("reward")).content())
            said.fire(Said(alex, "hello"), originOf(alex))
            repeat(2) { events.tick() }

            reached.names shouldContainExactly listOf("reward", "reward")
        }
    }

    test("an entry one chain reaches for two players rolls apart for each of them") {
        val said = plainSource(Said::class)
        val sam = protagonist("sam")
        val type = ProtagonistDefinition.id.use()
        val rolled = CopyOnWriteArrayList<Pair<List<Boolean>, Long>>()
        val reached =
            StepsReached { step ->
                if (step.event.entry.name == "gift") rolled += step.triggers().map { it.condition() } to step.random().nextLong()
                step.complete()
            }
        EventHarness(said, Event_startHandler(), reached.handler, held = setOf(alex, steve, sam)).use { events ->
            val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = type.toTemplate())
            val others =
                mapOf("steve" to steve, "sam" to sam).mapValues { (name, player) ->
                    listOf(liveReader(name, signature) { fromKotlin(player, signature.result) })
                }
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("one", "other")),
                    stepEntry("one", next = listOf("gift")).fillingIn(0, type, "steve()"),
                    stepEntry("other", next = listOf("gift")).fillingIn(0, type, "sam()"),
                    stepEntry(
                        "gift",
                        inputs = mapOf("protagonist" to type),
                        triggers = coins.map { link("nowhere", Var.Computed(formula("chance(0.5)"))) },
                    ),
                ).content(EngineFormulas(fixtureFormulas.functions + others, fixtureFormulas.typeNames)),
            )
            said.fire(Said(alex, "hello"), originOf(alex))
            repeat(4) { events.tick() }

            rolled shouldHaveSize 2
            rolled.map { it.first }.toSet() shouldHaveSize 2
            rolled.map { it.second }.toSet() shouldHaveSize 2
        }
    }

    test("a definition keeps its one roll in every event that reads it") {
        val said = plainSource(Said::class)
        val seen = CopyOnWriteArrayList<Pair<String, Boolean>>()
        val names = coins.indices.map { "odds$it" }
        val candidate = Param.Candidate(EventEntry::class.ruleType(), ofEvent = true)
        val resources: List<PublishedResource> =
            names.flatMap { name ->
                listOf(
                    definition(name, int, Var.Computed<Int, DefinitionScope>(formula("random(1, 1_000_000)"))),
                    saidEntry("reads $name", Var.Computed(formula("$name > 500_000", name))),
                )
            }
        EventHarness(said, after(Said::class, candidate) { _, values -> seen += values.rolled() }).use { events ->
            events.publish(FormulaPublication(*resources.toTypedArray()).content())
            repeat(3) {
                said.fire(Said(alex, "hello"), originOf(alex))
                events.tick()
            }

            seen shouldHaveSize 3 * names.size
            seen.toSet() shouldHaveSize names.size
        }
    }

    /** Rules that keep what every coin gave for an event, and what a step it started drew. */
    class Rolls {
        val flips = CopyOnWriteArrayList<Pair<String, Boolean>>()
        val steps = CopyOnWriteArrayList<Pair<Boolean, Long>>()
        val parts =
            listOf(
                after(Said::class, Param.Candidate(EventEntry::class.ruleType(), ofEvent = true)) { _, values ->
                    flips += values.rolled().takeIf { (entry) -> entry in coins } ?: return@after
                },
                Event_startHandler(),
                StepsReached { step -> steps += step.rolls() }.handler,
            )
    }
    val flipped =
        FormulaPublication(
            saidEntry("start", next = listOf("step")),
            rollingStep("step"),
            *coins
                .map {
                    saidEntry(it, coin)
                }.toTypedArray(),
        ).content()

    /** Checks that both engines rolled the same for each of [events] events, and each event apart from the others. */
    fun agree(
        here: Rolls,
        there: Rolls,
        events: Int,
    ) {
        here.flips shouldHaveSize events * coins.size
        there.flips shouldContainExactly here.flips
        here.flips.chunked(coins.size).toSet() shouldHaveSize events
        here.steps shouldHaveSize events
        there.steps shouldContainExactly here.steps
        here.steps.map { it.second }.toSet() shouldHaveSize events
    }

    test("an event sent to another engine that holds its player rolls the same on both, and again for the next") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val here = Rolls()
        val there = Rolls()
        val first = DeliveryEngine.start(sessions, "engine-a", parts = here.parts)
        val second = DeliveryEngine.start(sessions, "engine-b", parts = there.parts)
        val session = sessions.player()
        sessions.joined(first.engine, session)
        sessions.joined(second.engine, Session(session.protagonist, SessionId("other")))
        listOf(first, second).forEach { it.runtime.publish(flipped) }

        repeat(2) {
            first.runtime.emit(Said(session.protagonist, "hello"))
            sessions.store.advance(2.seconds)
        }

        agree(here, there, events = 2)
    }

    test("an event another engine observes rolls the same there as where its source raised it, and again for the next") {
        val sessions = SessionHarness(KeyValueStore.Memory(testScope)).apply { createBucket() }
        val here = Rolls()
        val there = Rolls()
        val chat = plainSource(Said::class)
        val source = DeliveryEngine.start(sessions, "engine-a", parts = here.parts + chat + shared(Said::class))
        val reader = DeliveryEngine.start(sessions, "engine-b", parts = there.parts + shared(Said::class))
        val session = sessions.player()
        sessions.joined(source.engine, session)
        sessions.joined(reader.engine, Session(session.protagonist, SessionId("panel")))
        listOf(source, reader).forEach { it.runtime.publish(flipped) }
        sessions.store.advance(SessionHarness.DEMAND_GRACE * 2)

        repeat(2) {
            chat.fire(Said(session.protagonist, "hello"))
            sessions.store.advance(2.seconds)
        }

        agree(here, there, events = 2)
    }

    test("events with the same number roll apart when another engine, another run or the realm raised them") {
        val engine = OccurrenceSource.Service("engine-a")
        val raised =
            listOf(
                OccurrenceId(engine, "run 1", "local-1"),
                OccurrenceId(engine, "run 2", "local-1"),
                OccurrenceId(OccurrenceSource.Service("engine-b"), "run 1", "local-1"),
                OccurrenceId(OccurrenceSource.RealmHost, "run 1", "local-1"),
            )

        raised.map { it.seed }.toSet() shouldHaveSize raised.size
    }
}

private const val PASSES = 4
