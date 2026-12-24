package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.Duel
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.verdict
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.Event
import com.typewritermc.events.EventContext
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.pass
import com.typewritermc.events.ruleType
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldHaveSize
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import java.util.concurrent.CopyOnWriteArrayList

/** What an engine rolls: the same for one event or chain however often it is read, and again for the next. */
val OccurrenceRollsTest by testSuite {
    val alex = protagonist("alex")
    val steve = protagonist("steve")
    val coin = Var.Computed<Boolean, EventContext<Said>>(formula("chance(0.5)"))
    // Enough coins that two events never land them all alike.
    val coins = List(32) { "coin $it" }

    @Suppress("UNCHECKED_CAST")
    suspend fun List<Any?>.rolled() = (single() as Candidate<EventEntry<Event>>).let { it.entry.name to it.condition() }

    /** What the condition of this step gives, and what the step draws itself. */
    @Suppress("UNCHECKED_CAST")
    suspend fun Triggered<EventEntry<*>>.rolls() = (this as Triggered<EventEntry<Event>>).condition() to random().nextLong()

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
                said.fire(Said(alex, "hello"))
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
        EventHarness(
            said,
            after(Said::class) { event, _ -> links(listOf("loop")).fire(Context.EMPTY.with(event), event.protagonist) },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("loop", coin, next = listOf("loop"))).content())

            val chains =
                List(16) {
                    passes.clear()
                    said.fire(Said(alex, "hello"))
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
        EventHarness(
            said,
            after(Said::class) { event, _ ->
                val reward = links(listOf("reward")).single()
                List(32) { reward }.fire(Context.EMPTY.with(event), event.protagonist)
            },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("reward", coin)).content())
            said.fire(Said(alex, "hello"))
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
            events.publish(FormulaPublication(saidEntry("start", next = listOf("reward")), saidEntry("reward", Var.Value(false))).content())
            repeat(2) { said.fire(Said(alex, "hello")) }
            repeat(2) { events.tick() }

            reached.names shouldContainExactly listOf("reward")
        }
    }

    test("an event about nobody rolls apart for each player it starts a chain for") {
        val duel = plainSource(Duel::class)
        val rolled = CopyOnWriteArrayList<Long>()
        val reached = StepsReached { step -> rolled += step.random().nextLong() }
        EventHarness(
            duel,
            after(Duel::class) { event, _ ->
                val reward = links(listOf("reward"))
                reward.fire(Context.EMPTY.with(event), event.attacker)
                reward.fire(Context.EMPTY.with(event), event.defender)
            },
            reached.handler,
            held = setOf(alex, steve),
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("reward", Var.Value(false))).content())
            duel.fire(Duel(alex, steve))
            repeat(2) { events.tick() }

            rolled shouldHaveSize 2
            rolled.toSet() shouldHaveSize 2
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
                said.fire(Said(alex, "hello"))
                events.tick()
            }

            seen shouldHaveSize 3 * names.size
            seen.toSet() shouldHaveSize names.size
        }
    }
}

private const val PASSES = 4
