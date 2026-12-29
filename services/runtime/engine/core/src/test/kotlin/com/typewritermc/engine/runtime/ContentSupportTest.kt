package com.typewritermc.engine.runtime

import com.typewritermc.engine.runtime.testing.elementOf
import com.typewritermc.engine.runtime.testing.excluding
import com.typewritermc.engine.runtime.testing.gatewayWithoutFixtureEvents
import com.typewritermc.engine.runtime.testing.importing
import com.typewritermc.engine.runtime.testing.pageOf
import com.typewritermc.engine.runtime.testing.publicationOf
import com.typewritermc.engine.runtime.testing.reading
import com.typewritermc.engine.runtime.testing.shard
import com.typewritermc.engine.values.testing.AnnouncedDefinition
import com.typewritermc.engine.values.testing.SaidDefinition
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.eventEntry
import com.typewritermc.engine.values.testing.recordDefinition
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.sequencePage
import com.typewritermc.engine.values.testing.text
import com.typewritermc.events.Event
import com.typewritermc.formula.Var
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.types.toTemplate
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldStartWith
import kotlinx.coroutines.test.runTest
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.compiled_content.RuntimeCompilationFacts

/** An engine runs, book by book, what it supports of content that was compiled for another engine. */
val ContentSupportTest by testSuite {
    /** A book on the shared core alone, whose page holds one Definition named `<id> text`. */
    fun plainBook(
        id: String,
        vararg links: CompiledEdge,
    ): Array<RuntimeCompilationFacts> {
        val owned = pageOf(id, "$id page")
        return arrayOf(
            shard(book(id, Var.Value(true)), edges = listOf(owned)),
            shard(
                sequencePage("$id page", book = id),
                definition("$id text", text, Var.Value("hello")),
                edges = listOf(owned, elementOf("$id page", "$id text")) + links,
            ),
        )
    }

    /** A book with one entry named `fight said` about an event the receiving engine does not have. */
    fun fightBook(vararg links: CompiledEdge): Array<RuntimeCompilationFacts> {
        val owned = pageOf("fight", "fight page")
        return arrayOf(
            shard(book("fight", Var.Value(true)), edges = listOf(owned)),
            shard(
                sequencePage("fight page", book = "fight"),
                saidEntry("fight said", page = "fight page"),
                edges = listOf(owned, elementOf("fight page", "fight said")) + links,
            ),
        )
    }

    fun AdmittedPublication.resources() = graph.resources.keys.map { it.source.value }

    suspend fun admitted(vararg facts: RuntimeCompilationFacts): AdmittedPublication {
        val applied = mutableListOf<AdmittedPublication>()
        gatewayWithoutFixtureEvents(ContentSupport.PER_BOOK) { applied += it }.apply(publicationOf(*facts))
        return applied.single()
    }

    test("a book that uses a type the engine lacks is left out as a whole and the other books run") {
        runTest {
            val admitted = admitted(*fightBook(), *plainBook("welcome"))

            admitted.resources() shouldContainExactlyInAnyOrder listOf("welcome", "welcome page", "welcome text")
            val leftOut = admitted.leftOut.single()
            leftOut.unknownTypes shouldBe setOf(SaidDefinition.id)
            leftOut.name shouldBe "\"fight\" (fight)"
            leftOut.reason shouldContain "e1f0000000000000000000000000a001"
        }
    }

    test("a book that links to a left out book is left out too, however far the links go") {
        runTest {
            val greets = reading("welcome text", "fight said")
            val follows = reading("tour text", "welcome text")
            val admitted =
                admitted(
                    *fightBook(greets),
                    *plainBook("welcome", greets, follows),
                    *plainBook("tour", follows),
                    *plainBook("calm"),
                )

            admitted.resources() shouldContainExactlyInAnyOrder listOf("calm", "calm page", "calm text")
            admitted.leftOut.drop(1) shouldContainExactly
                listOf(
                    LeftOutContent("\"welcome\" (welcome)", needs = setOf("\"fight\" (fight)")),
                    LeftOutContent("\"tour\" (tour)", needs = setOf("\"welcome\" (welcome)")),
                )
        }
    }

    test("a book that a left out book links to still runs, without the link") {
        runTest {
            val link = reading("fight said", "welcome text")
            val admitted = admitted(*fightBook(link), *plainBook("welcome", link))

            admitted.resources() shouldContainExactlyInAnyOrder listOf("welcome", "welcome page", "welcome text")
            admitted.graph.edges shouldContainExactlyInAnyOrder
                listOf(pageOf("welcome", "welcome page"), elementOf("welcome page", "welcome text"))
        }
    }

    test("a book that imports or excludes a left out book, and uses nothing of it, still runs") {
        runTest {
            val imports = importing("welcome", "fight")
            val excludes = excluding("tour", "fight")
            val admitted =
                admitted(
                    *fightBook(imports, excludes),
                    *plainBook("welcome", imports),
                    *plainBook("tour", excludes),
                )

            admitted.leftOut.map { it.name } shouldContainExactly listOf("\"fight\" (fight)")
            admitted.resources() shouldContainExactlyInAnyOrder
                listOf("welcome", "welcome page", "welcome text", "tour", "tour page", "tour text")
        }
    }

    test("a unit outside every book runs although it links to a left out book") {
        runTest {
            val link = reading("shared", "fight said")
            val shared = shard(definition("shared", text, Var.Value("hello")), edges = listOf(link))
            val admitted = admitted(*fightBook(link), shared)

            admitted.resources() shouldContainExactly listOf("shared")
            admitted.graph.edges.shouldBeEmpty()
        }
    }

    test("an engine the content was compiled for refuses the publication when it lacks a type") {
        runTest {
            val gateway = gatewayWithoutFixtureEvents(ContentSupport.COMPLETE)

            shouldThrow<IllegalStateException> {
                gateway.apply(publicationOf(*fightBook(), *plainBook("welcome")))
            }.message shouldStartWith "A referenced runtime declaration is unavailable: "
            gateway.graph.shouldBeNull()
        }
    }

    test("a left out book that changes a type the engine knows refuses the publication") {
        runTest {
            val (book, page) = fightBook()
            val changed = recordDefinition(ProtagonistDefinition.id, "other" to text.toTemplate())
            val corrupt = page.copy(types = page.types.map { if (it.id == changed.id) changed else it })
            val gateway = gatewayWithoutFixtureEvents(ContentSupport.PER_BOOK)

            shouldThrow<IllegalArgumentException> {
                gateway.apply(publicationOf(book, corrupt, *plainBook("welcome")))
            }.message shouldStartWith "Compiled type meaning differs from the accepted runtime catalog: "
            gateway.graph.shouldBeNull()
        }
    }

    test("a left out book that names a type it does not declare refuses the publication") {
        runTest {
            val (book, page) = fightBook()
            val both =
                shard(
                    sequencePage("fight page", book = "fight"),
                    saidEntry("fight said", page = "fight page"),
                    eventEntry<Event>("fight announced", AnnouncedDefinition.id, page = "fight page"),
                    edges = page.edges + elementOf("fight page", "fight announced"),
                )
            val corrupt = both.copy(types = both.types.filterNot { it.id == AnnouncedDefinition.id })
            val gateway = gatewayWithoutFixtureEvents(ContentSupport.PER_BOOK)

            shouldThrow<IllegalArgumentException> {
                gateway.apply(publicationOf(book, corrupt, *plainBook("welcome")))
            }.message shouldStartWith "Compiled content names a type it does not declare: "
            gateway.graph.shouldBeNull()
        }
    }

    test("a type that is neither known nor declared refuses the publication instead of leaving the book out") {
        runTest {
            val (book, page) = fightBook()
            val corrupt = page.copy(types = page.types.filterNot { it.id == SaidDefinition.id })
            val gateway = gatewayWithoutFixtureEvents(ContentSupport.PER_BOOK)

            shouldThrow<IllegalStateException> {
                gateway.apply(publicationOf(book, corrupt, *plainBook("welcome")))
            }.message shouldStartWith "A referenced runtime declaration is unavailable: "
            gateway.graph.shouldBeNull()
        }
    }
}
