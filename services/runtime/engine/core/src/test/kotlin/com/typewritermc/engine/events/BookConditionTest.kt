package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.CandidatesRan
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.Knock
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.values.BookApplies
import com.typewritermc.engine.values.EngineFormulas
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.TestClock
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.fillingIn
import com.typewritermc.engine.values.testing.fixtureFormulas
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.pagedBook
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.sequencePage
import com.typewritermc.engine.values.testing.stepEntry
import com.typewritermc.formula.Var
import com.typewritermc.formula.eval.evaluationTime
import com.typewritermc.identity.Identity
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookContext
import com.typewritermc.live.liveReader
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import java.util.logging.Handler
import java.util.logging.LogRecord
import java.util.logging.Logger
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Instant

/** Content of a book whose condition does not hold for a protagonist acts as if it did not exist for that protagonist. */
val BookConditionTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val samOnly = Var.Computed<Boolean, BookContext>(formula("protagonist.principal.id == \"sam\""))

    listOf(
        Triple("an entry runs as a candidate only for the protagonists its book applies to", samOnly, listOf<Identity>(sam)),
        Triple(
            "an entry of a book with the default condition runs for everyone",
            Var.Value<Boolean, BookContext>(true),
            listOf<Identity>(alex, sam),
        ),
        Triple(
            "an entry of a book whose condition fails to evaluate runs for nobody",
            Var.Computed<Boolean, BookContext>(formula("missing")),
            emptyList(),
        ),
    ).forEach { (name, condition, expected) ->
        test(name) {
            val said = plainSource(Said::class)
            val ran = CandidatesRan(Said::class)
            EventHarness(said, ran.handler, held = setOf(alex, sam)).use { events ->
                events.publish(FormulaPublication(*pagedBook("quests", condition), saidEntry("greeting", page = "quests page")).content())

                said.fire(Said(alex, "hello"))
                said.fire(Said(sam, "hello"))

                ran.subjects shouldContainExactly expected
            }
        }
    }

    test("an entry whose book the publication does not hold runs for nobody") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(said, ran.handler).use { events ->
            events.publish(
                FormulaPublication(sequencePage("orphan page", book = "gone"), saidEntry("greeting", page = "orphan page")).content(),
            )

            said.fire(Said(alex, "hello"))

            ran.subjects shouldContainExactly emptyList()
        }
    }

    test("a link into an entry whose book does not apply to the subject is skipped") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(said, Event_startHandler(), reached.handler, held = setOf(alex, sam)).use { events ->
            events.publish(
                FormulaPublication(
                    *pagedBook("open", Var.Value(true)),
                    saidEntry("start", page = "open page", next = listOf("gated step")),
                    *pagedBook("gated", samOnly),
                    stepEntry("gated step", page = "gated page"),
                ).content(),
            )

            said.fire(Said(alex, "hello"))
            said.fire(Said(sam, "hello"))
            // The start runs at the first tick end; the step its link starts, at the next.
            events.tick()
            events.tick()

            reached.runs shouldContainExactly listOf("gated step" to sam)
        }
    }

    test("the protagonist a link fills in is whose the entry runs for, and decides whether its book applies") {
        val said = plainSource(Said::class)
        val reached = StepsReached { it.complete() }
        val player = ProtagonistDefinition.id.use()
        val signature = FunctionTypeTemplate(context = emptyList(), parameters = emptyList(), result = player.toTemplate())
        val partner = liveReader("partner", signature) { fromKotlin(sam, signature.result) }
        EventHarness(said, Event_startHandler(), reached.handler, held = setOf(alex, sam)).use { events ->
            events.publish(
                FormulaPublication(
                    *pagedBook("open", Var.Value(true)),
                    saidEntry("start", page = "open page", next = listOf("first")),
                    stepEntry("first", page = "open page", next = listOf("same", "partner")).fillingIn(1, player, "partner()"),
                    *pagedBook("gated", samOnly),
                    stepEntry("same", page = "gated page"),
                    stepEntry("partner", page = "gated page", inputs = mapOf("protagonist" to player), next = listOf("behind")),
                    stepEntry("behind", page = "open page"),
                ).content(
                    EngineFormulas(fixtureFormulas.functions + ("partner" to listOf(partner)), fixtureFormulas.typeNames),
                ),
            )

            said.fire(Said(alex, "hello"))
            repeat(4) { events.tick() }

            reached.runs shouldContainExactly listOf("first" to alex, "partner" to sam, "behind" to sam)
        }
    }

    test("an occurrence about a session gets the entries of the books that apply to the session's protagonist") {
        val knocks = plainSource(Knock::class)
        val ran = CandidatesRan(Knock::class, ofEvent = false)
        EventHarness(knocks, ran.handler, held = setOf(alex, sam)).use { events ->
            events.publish(FormulaPublication(*pagedBook("quests", samOnly), saidEntry("greeting", page = "quests page")).content())

            knocks.fire(Knock(sessionOf(alex)))
            knocks.fire(Knock(sessionOf(sam)))

            ran.subjects shouldContainExactly listOf(sessionOf(sam))
        }
    }

    test("a book's condition reads the engine asking") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(said, ran.handler).use { events ->
            val readsEngine = Var.Computed<Boolean, BookContext>(formula("engine == engine"))
            events.publish(FormulaPublication(*pagedBook("engine", readsEngine), saidEntry("greeting", page = "engine page")).content())

            said.fire(Said(alex, "hello"))

            ran.subjects shouldContainExactly listOf(alex)
        }
    }

    test("a protagonist who arrives while the book is published gets its content once its condition holds, and others still do not") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(said, ran.handler).use { events ->
            events.publish(FormulaPublication(*pagedBook("quests", samOnly), saidEntry("greeting", page = "quests page")).content())
            events.join(sam)

            said.fire(Said(alex, "hello"))
            said.fire(Said(sam, "hello"))

            ran.subjects shouldContainExactly listOf(sam)
        }
    }

    test("the event that brings a protagonist in reaches the books that apply to them") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(said, ran.handler, answerWithin = 5.seconds).use { events ->
            events.publish(FormulaPublication(*pagedBook("quests", samOnly), saidEntry("greeting", page = "quests page")).content())

            events.owning {
                events.join(sam)
                said.keys.map { it.subject } shouldContainExactly listOf(sam)
                said.fire(Said(sam, "hello"))
            }

            ran.subjects shouldContainExactly listOf(sam)
        }
    }

    test("a publication that changes a book's condition decides whom the next occurrence reaches") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(said, ran.handler, held = setOf(alex, sam)).use { events ->
            events.publish(FormulaPublication(*pagedBook("quests", samOnly), saidEntry("greeting", page = "quests page")).content())
            said.fire(Said(alex, "hello"))

            val alexOnly = Var.Computed<Boolean, BookContext>(formula("protagonist.principal.id == \"alex\""))
            events.publish(FormulaPublication(*pagedBook("quests", alexOnly), saidEntry("greeting", page = "quests page")).content())
            said.fire(Said(alex, "hello"))
            said.fire(Said(sam, "hello"))

            ran.subjects shouldContainExactly listOf(alex)
        }
    }

    test("a book opens when its time comes, without a publication") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        val clock = TestClock()
        EventHarness(said, ran.handler, clock = clock).use { events ->
            events.publish(clocked(clock.evaluationTime() + 2.seconds))
            said.fire(Said(alex, "too early"))
            ran.subjects shouldContainExactly emptyList()

            clock += 2.seconds
            events.second()
            said.fire(Said(alex, "on time"))

            ran.subjects shouldContainExactly listOf(alex)
        }
    }

    test("a book whose condition keeps failing as time passes is logged once") {
        val logged = mutableListOf<LogRecord>()
        val log = Logger.getLogger(BookApplies::class.java.name)
        val handler =
            object : Handler() {
                override fun publish(record: LogRecord) {
                    logged += record
                }

                override fun flush() = Unit

                override fun close() = Unit
            }
        val clock = TestClock()
        log.addHandler(handler)
        try {
            EventHarness(clock = clock).use { events ->
                val failing = Var.Computed<Boolean, BookContext>(formula("now >= now && 1 / 0 == 1"))
                events.publish(
                    FormulaPublication(*pagedBook("failing once", failing), saidEntry("greeting", page = "failing once page")).content(),
                )
                val book = BookApplies(ResourceIdentity(ResourceId("failing once")), alex)
                events.observe(book).use {
                    repeat(3) {
                        clock += 1.seconds
                        events.second()
                        events.read(book) shouldBe false
                    }
                }
            }
        } finally {
            log.removeHandler(handler)
        }
        logged.count { "failing once" in it.message } shouldBe 1
    }

    test("the runtime follows its clock by itself while a book reads it") {
        val clock = TestClock()
        EventHarness(clock = clock).use { events ->
            events.publish(clocked(clock.evaluationTime() + 2.seconds))
            val book = BookApplies(ResourceIdentity(ResourceId("seasonal")), alex)
            events.read(book) shouldBe false
            clock += 2.seconds

            // Reading never moves the graph's time, so only the runtime's own tick can open the book.
            withContext(Dispatchers.Default) {
                withTimeout(10.seconds) { while (!events.read(book)) delay(20.milliseconds) }
            }
        }
    }
}

/** An entry in a book that opens at [opening]. */
private fun clocked(opening: Instant) =
    FormulaPublication(
        definition("opening", instant, Var.Value(opening)),
        *pagedBook("seasonal", Var.Computed(formula("now >= opening", "opening"))),
        saidEntry("greeting", page = "seasonal page"),
    ).content()
