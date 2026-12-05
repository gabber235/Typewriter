package com.typewritermc.engine.events

import com.typewritermc.engine.events.testing.CandidatesRan
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.Knock
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.events.testing.sessionOf
import com.typewritermc.engine.values.HeldBookConditions
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.sequencePage
import com.typewritermc.events.SessionArrived
import com.typewritermc.formula.Var
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.library.BookContext
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldNotContain
import java.util.concurrent.CopyOnWriteArrayList

/** BOOK-U: content of a book whose condition is false for a protagonist acts as if it does not exist for it. */
val BookConditionTest by testSuite {
    val alex = protagonist("alex")
    val sam = protagonist("sam")
    val samOnly = Var.Computed<Boolean, BookContext>(formula("protagonist.principal.id == \"sam\""))

    listOf(
        Triple("an entry runs as a candidate only for the protagonists its book applies to", samOnly, listOf<Identity>(sam)),
        Triple("an entry of a book whose condition fails to evaluate runs for nobody", Var.Computed(formula("missing")), emptyList()),
    ).forEach { (name, condition, expected) ->
        test(name) {
            val said = plainSource(Said::class)
            val ran = CandidatesRan(Said::class)
            EventHarness(
                said,
                ran.handler,
                held = setOf(alex, sam),
            ).use { events ->
                events.publish(
                    FormulaPublication(
                        book("quests", condition),
                        sequencePage("sequence", book = "quests"),
                        saidEntry("greeting"),
                    ).content(),
                )

                said.fire(Said(alex, "hello"))
                said.fire(Said(sam, "hello"))

                ran.subjects shouldContainExactly expected
            }
        }
    }

    test("a link into an entry whose book does not apply to the subject is skipped") {
        val said = plainSource(Said::class)
        val reached = StepsReached()
        EventHarness(
            said,
            Event_startHandler(),
            reached.handler,
            held = setOf(alex, sam),
        ).use { events ->
            events.publish(
                FormulaPublication(
                    book("open", Var.Value(true)),
                    sequencePage("open page", book = "open"),
                    saidEntry("start", page = "open page", next = listOf("gated step")),
                    book("gated", samOnly),
                    sequencePage("gated page", book = "gated"),
                    saidEntry("gated step", condition = Var.Value(false), page = "gated page"),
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

    test("a subject that is no protagonist always gets the entries of a book") {
        val knocks = plainSource(Knock::class)
        val ran = CandidatesRan(Knock::class, ofEvent = false)
        EventHarness(
            knocks,
            ran.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(
                    book("closed", Var.Value(false)),
                    sequencePage("sequence", book = "closed"),
                    saidEntry("greeting"),
                ).content(),
            )

            knocks.fire(Knock(sessionOf(alex)))

            ran.subjects shouldContainExactly listOf(sessionOf(alex))
        }
    }

    test("a book's condition reads the engine asking") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(
            said,
            ran.handler,
        ).use { events ->
            val readsEngine = Var.Computed<Boolean, BookContext>(formula("engine == engine"))
            events.publish(
                FormulaPublication(book("engine", readsEngine), sequencePage("sequence", book = "engine"), saidEntry("greeting")).content(),
            )

            said.fire(Said(alex, "hello"))

            ran.subjects shouldContainExactly listOf(alex)
        }
    }

    test("a protagonist who arrives while the book is published gets its content once its condition holds, and others still do not") {
        val said = plainSource(Said::class)
        val ran = CandidatesRan(Said::class)
        EventHarness(
            said,
            ran.handler,
        ).use { events ->
            events.publish(
                FormulaPublication(book("quests", samOnly), sequencePage("sequence", book = "quests"), saidEntry("greeting")).content(),
            )
            events.join(sam)

            said.fire(Said(alex, "hello"))
            said.fire(Said(sam, "hello"))

            ran.subjects shouldContainExactly listOf(sam)
        }
    }

    test("a book's condition is demanded for a protagonist when its SessionArrived runs, and no longer once it left") {
        val demanded = CopyOnWriteArrayList<Set<Pair<ResourceId, Protagonist>>>()
        lateinit var events: EventHarness
        events =
            EventHarness(after(SessionArrived::class) { _, _ -> demanded += events.read(HeldBookConditions).keys })
        events.use {
            events.publish(
                FormulaPublication(book("quests", samOnly), sequencePage("sequence", book = "quests"), saidEntry("greeting")).content(),
            )

            events.join(sam)
            events.tick()

            demanded.last() shouldContain (ResourceId("quests") to sam)
            events.leave(sam)
            events.read(HeldBookConditions).keys shouldNotContain (ResourceId("quests") to sam)
        }
    }
}
