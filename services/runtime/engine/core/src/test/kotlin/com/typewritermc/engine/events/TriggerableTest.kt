package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.LivePlayers
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.values.testing.FixtureCatalog
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.links
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.text
import com.typewritermc.events.Context
import com.typewritermc.events.EventContext
import com.typewritermc.events.Output
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.emit
import com.typewritermc.formula.DynamicProvider
import com.typewritermc.formula.Dynamics
import com.typewritermc.formula.Var
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Decision
import com.typewritermc.stored.GuardedWrite
import com.typewritermc.stored.Local
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Submissions
import com.typewritermc.stored.Write
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.reflect.typeOf

/** How an entry's links lead a chain on to the entries they point at. */
val TriggerableTest by testSuite {
    val alex = protagonist("alex")
    // A step is an event entry that never starts on the event itself, so only links reach it.
    val never = Var.Value<Boolean, EventContext<Said>>(false)

    test("an advanced local chain never reopens and only a synchronous refusal selects the alternative") {
        val history = mutableListOf<String>()
        val pending = CompletableDeferred<Decision>()

        suspend fun route(attempt: Attempt) =
            attempt.advance(next = { history += "continue" }, refused = { history += "${it.stage}: ${it.message}" })

        route(Local(pending))
        pending.complete(Refused("late"))
        route(Refused("guard"))
        history shouldContainExactly listOf("continue", "Changes: guard")
    }

    /** A step named [id] that goes on to [next], or to [refused] when it is refused, and makes [changes]. */
    fun step(
        id: String,
        next: List<String> = emptyList(),
        refused: List<String> = emptyList(),
        changes: Changes = Changes.NONE,
    ): PublishedResource {
        val entry = saidEntry(id, never, next)

        @Suppress("UNCHECKED_CAST")
        val value = entry.value as EventEntry<Said>
        return entry.copy(value = value.copy(refused = links(refused), changes = Var.Value(changes)))
    }

    fun producer(id: String) = ResourceIdentity<EventEntry<*>>(ResourceId(id))
    val amount = Output<Int>("amount", typeOf<Int>())
    val note = Output<String>("note", typeOf<String>())
    val heard = eventOutput(Said::class).of(Said(alex, "go"))
    val giving = FixtureCatalog(dynamics = listOf(StepOutputs))

    /**
     * What came of one chain through a step named "crossing" that ran [action]: the steps after it, the refusal and the
     * amount and note each found, what the player was told, and the writes the step handed in, which are all refused.
     */
    class Crossing(
        private val refusedLinks: List<String>,
        private val action: suspend (Triggered<EventEntry<*>>) -> Unit,
    ) {
        val steps = CopyOnWriteArrayList<String>()
        val refusals = CopyOnWriteArrayList<Refusal?>()
        val amounts = CopyOnWriteArrayList<Int?>()
        val notes = CopyOnWriteArrayList<String?>()
        val writes = RefusedWrites("The purse is empty")
        val players = LivePlayers(alex)

        suspend fun run(): Crossing {
            val paid = Changes("crossing", "changes", emptyMap())
            val said = plainSource(Said::class)
            val reached =
                StepsReached { step ->
                    if (step.event.entry.name == "crossing") return@StepsReached action(step)
                    steps += step.event.entry.name
                    refusals += step.context.output(producer("crossing"), refusalOutput)
                    amounts += step.context.output(producer("crossing"), amount)
                    notes += step.context.output(producer("crossing"), note)
                }
            EventHarness(said, Event_startHandler(), reached.handler, players, writes = writes).use { events ->
                events.publish(
                    FormulaPublication(
                        saidEntry("start", next = listOf("crossing")),
                        step("crossing", next = listOf("landed"), refused = refusedLinks, changes = paid),
                        step("landed"),
                        step("stranded"),
                        catalog = giving,
                    ).content(),
                )
                said.fire(Said(alex, "go"))
                repeat(3) { events.tick() }
            }
            return this
        }
    }

    test("a step whose action is refused makes no changes and goes on through its refused links, which read why") {
        val crossing = Crossing(listOf("stranded")) { it.refuse("The ferry is full", heard, amount.of(3)) }.run()

        crossing.steps shouldContainExactly listOf("stranded")
        crossing.refusals shouldContainExactly listOf(Refusal("The ferry is full", RefusalStage.Action))
        crossing.amounts shouldContainExactly listOf(3)
        crossing.writes.asked shouldBe 0
        crossing.players.lines(alex) shouldBe emptyList()
    }

    test("a step whose changes are refused says that its action was done, and still gives what the action gave") {
        val crossing = Crossing(listOf("stranded")) { it.complete(heard, amount.of(3)) }.run()

        crossing.steps shouldContainExactly listOf("stranded")
        crossing.refusals shouldContainExactly listOf(Refusal("The purse is empty", RefusalStage.Changes))
        crossing.amounts shouldContainExactly listOf(3)
        crossing.writes.asked shouldBe 1
        crossing.players.lines(alex) shouldBe emptyList()
    }

    test("without refused links a refusal is told to the player and the chain ends") {
        val action = Crossing(emptyList()) { it.refuse("The ferry is full", heard) }.run()
        val changes = Crossing(emptyList()) { it.complete(heard) }.run()

        action.steps shouldBe emptyList()
        action.players.lines(alex) shouldContainExactly listOf("The ferry is full")
        changes.steps shouldBe emptyList()
        changes.players.lines(alex) shouldContainExactly listOf("The purse is empty")
    }

    test("what a step's links do not declare, or do not get, fails it before it makes changes or starts a link") {
        val undeclared = Output<Int>("surprise", typeOf<Int>())
        val mistyped = Output<String>("amount", typeOf<String>())
        val wrong =
            listOf<suspend (Triggered<EventEntry<*>>) -> Unit>(
                { it.complete(heard, undeclared.of(3)) },
                // Every link gives the event.
                { it.complete(amount.of(3)) },
                { it.complete(heard, mistyped.of("three")) },
                // Only the links it goes on through when all went well declare a note.
                { it.refuse("The ferry is full", heard, note.of("later")) },
            )

        wrong.forEach { action ->
            val crossing = Crossing(listOf("stranded"), action).run()

            crossing.steps shouldBe emptyList()
            crossing.writes.asked shouldBe 0
            crossing.players.lines(alex) shouldBe emptyList()
        }
    }

    test("a refusal of the changes passes on only what the refused links declare") {
        val crossing = Crossing(listOf("stranded")) { it.complete(heard, amount.of(3), note.of("kept")) }.run()

        crossing.steps shouldContainExactly listOf("stranded")
        crossing.amounts shouldContainExactly listOf(3)
        crossing.notes shouldContainExactly listOf(null)
    }

    test("an unexpected failure is no refusal: no link starts, no changes are made and the player is told nothing") {
        val crossing = Crossing(listOf("stranded")) { error("the dock is gone") }.run()

        crossing.steps shouldBe emptyList()
        crossing.writes.asked shouldBe 0
        crossing.players.lines(alex) shouldBe emptyList()
    }

    test("the event reaches the steps after its entry as what that entry produced, and not as their own input") {
        val said = plainSource(Said::class)
        val contexts = CopyOnWriteArrayList<Context>()
        val reached = StepsReached { step -> contexts += step.context }
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("reward")), saidEntry("reward", never)).content())
            said.fire(Said(alex, "hello"))
            repeat(2) { events.tick() }
        }

        val context = contexts.single()
        context.output(producer("start"), eventOutput(Said::class)) shouldBe Said(alex, "hello")
        context.output(producer("reward"), eventOutput(Said::class)) shouldBe null
        context.inputs shouldBe emptyMap()
    }

    test("a loop that leaves through another link takes along only what its last visit gave") {
        val said = plainSource(Said::class)
        val gate = producer("gate")
        val found = CopyOnWriteArrayList<List<Any?>>()
        val reached =
            StepsReached { step ->
                found += listOf(amount, note, refusalOutput).map { step.context.output(gate, it) }
                when {
                    step.event.entry.name != "gate" -> Unit
                    found.size == 1 -> step.complete(heard, amount.of(1), note.of("again"))
                    else -> step.refuse("enough", heard, amount.of(2))
                }
            }
        EventHarness(said, Event_startHandler(), reached.handler).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("gate")),
                    step("gate", next = listOf("gate"), refused = listOf("done")),
                    step("done"),
                    catalog = giving,
                ).content(),
            )
            said.fire(Said(alex, "go"))
            repeat(4) { events.tick() }
        }

        found shouldContainExactly
            listOf(
                listOf(null, null, null),
                listOf(1, "again", null),
                listOf(2, null, Refusal("enough", RefusalStage.Action)),
            )
    }

    test("going on through a chosen set of links starts only those entries") {
        val said = plainSource(Said::class)
        val reached =
            StepsReached { step ->
                if (step.event.entry.name == "gate") step.complete(step.triggers().filter { it.target.value != "passed over" }, heard)
            }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("gate")),
                    saidEntry("gate", never, next = listOf("chosen", "passed over")),
                    saidEntry("chosen", never),
                    saidEntry("passed over", never),
                ).content(),
            )

            said.fire(Said(alex, "go"))
            // One tick per link level: each start a link fires runs at the next tick end.
            events.tick()
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("gate", "chosen")
        }
    }

    test("a step that goes on to an entry it stores no link to fails before it makes changes") {
        val crossing = Crossing(listOf("stranded")) { it.complete(links(listOf("stranded", "start")), heard) }.run()

        crossing.steps shouldBe emptyList()
        crossing.writes.asked shouldBe 0
    }

    test("a step never runs as an event of its own, which would bring nothing along") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        val refused = CopyOnWriteArrayList<Boolean>()
        val entry = saidEntry("reward", never)
        EventHarness(
            said,
            after(Said::class) { event, _ ->
                val step = TriggeredEvent(ResourceIdentity(ResourceId("reward")), entry.value as EventEntry<*>, event.protagonist)
                refused += runCatching { emit(step) }.isFailure
            },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(entry).content())

            said.fire(Said(alex, "hello"))
            repeat(2) { events.tick() }

            refused shouldContainExactly listOf(true)
            reached.names shouldBe emptyList()
        }
    }

    test("firing one link three times in one call starts its entry three times") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(
            said,
            after(Said::class) { event, _ ->
                val reward = links(listOf("reward")).single()
                listOf(reward, reward, reward).fire(Context.EMPTY, event.protagonist)
            },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("reward", never)).content())

            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward", "reward", "reward")
        }
    }

    test("three equal fires in one tick still start the entry once") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(
            said,
            after(Said::class) { event, _ -> links(listOf("reward")).fire(Context.EMPTY, event.protagonist) },
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("reward", never)).content())

            repeat(3) { said.fire(Said(alex, "hello")) }
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("reward")
        }
    }

    test("a step fires the links stored in the publication applied now") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.complete(heard) }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(FormulaPublication(saidEntry("start", next = listOf("old step")), saidEntry("old step", never)).content())
            events.publish(
                FormulaPublication(
                    saidEntry("start", next = listOf("new step")),
                    saidEntry("new step", never, next = listOf("end")),
                    saidEntry("end", never),
                ).content(),
            )

            said.fire(Said(alex, "hello"))
            events.tick()
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf("new step", "end")
        }
    }

    test("a start whose entry the publication applied when it runs no longer holds is dropped, never run against the old one") {
        val said = plainSource(Said::class)
        val reached = StepsReached { step -> step.complete(heard) }
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(saidEntry("start", next = listOf("removed step")), saidEntry("removed step", never)).content(),
            )

            said.fire(Said(alex, "hello"))
            // The start runs and fires its link; the linked start waits for the next tick end.
            events.tick()
            events.publish(FormulaPublication(saidEntry("start")).content())
            events.tick()
            events.tick()

            reached.names shouldContainExactly listOf()
        }
    }
}

/** Lets the steps of these tests give an amount on either kind of link, and a note only when they went well. */
private object StepOutputs : DynamicProvider {
    override fun Dynamics.register() {
        produces(EventEntryFields.triggers) {
            field("amount", int, optional = true)
            field("note", text, optional = true)
        }
        produces(EventEntryFields.refused) { field("amount", int, optional = true) }
    }
}

/** Stands in for the engine's stored data, which needs a realm: it refuses every write with [message]. */
private class RefusedWrites(
    private val message: String,
) : Submissions {
    var asked = 0
        private set

    override suspend fun submit(write: Write): Attempt = Refused(message).also { asked++ }

    override suspend fun submit(write: GuardedWrite): Decision = Refused(message).also { asked++ }
}
