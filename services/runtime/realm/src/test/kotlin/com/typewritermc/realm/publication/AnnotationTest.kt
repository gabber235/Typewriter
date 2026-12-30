package com.typewritermc.realm.publication

import com.typewritermc.elements.area
import com.typewritermc.elements.name
import com.typewritermc.elements.note
import com.typewritermc.elements.text
import com.typewritermc.engine.pages.StaticPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.checking.RealmCheckRuntime
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.hookCatalog
import com.typewritermc.realm.testing.meaningOf
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.fixtureStaticEntry
import com.typewritermc.testing.routes.name
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.kernel.v1.resource_id.ResourceId

private class AnnotatedPage(
    val page: ResourceId,
    val smith: ResourceId,
    val note: ResourceId,
    val area: ResourceId,
)

val AnnotationTest by testSuite {
    val annotated =
        setup("annotated-page") {
            library {
                books.book("town") {
                    pages.staticPage("market") {
                        val smith = elements.fixtureStaticEntry("smith") { name("smith") }
                        val note =
                            elements.note("todo") {
                                name("smith")
                                text("The smith needs **more** to say.")
                            }
                        val area = elements.area("stalls") { name("stalls") }
                        AnnotatedPage(handle.id.toSkir(), smith.id.toSkir(), note.id.toSkir(), area.id.toSkir())
                    }
                }
            }
        }
    val catalog = hookCatalog()

    test("the engine gets the page and its entries, and never its notes and areas") {
        withSetup(annotated, catalog = catalog) { town ->
            val published = publishToEngine()

            (published.resources.keys intersect setOf(town.page, town.smith, town.note, town.area)) shouldBe setOf(town.page, town.smith)
            (published.resources.getValue(town.page) as StaticPage).elements.map { it.target.toSkir() } shouldBe listOf(town.smith)
        }
    }

    test("a formula never means a note, so a note named after an entry leaves that name to the entry") {
        withSetup(annotated, catalog = catalog) { town ->
            meaningOf(town.smith, "smith") shouldBe listOf(town.smith)
            meaningOf(town.smith, "stalls").shouldBeEmpty()
        }
    }

    test("a problem on a note does not keep the page out of the game") {
        fun marketWithNote(noteName: String) =
            setup("market-with-note") {
                library {
                    books.book("town") {
                        title("Town")
                        pages.staticPage("market") {
                            name("Market")
                            elements.note("todo") { name(noteName) }.id.toSkir()
                        }
                    }
                }
            }

        suspend fun RealmFixture.blockers() =
            views.capture().use { captured ->
                RealmCheckRuntime(views, telemetry.telemetry).use { checks ->
                    AuthoringAcceptance(views, checks)
                        .evaluate(captured)
                        .findings
                        .filter { it.severity == DiagnosticSeverity.ERROR }
                        .map { it.code }
                }
            }

        // The types of the fixture have problems of their own.
        lateinit var before: List<String>
        withSetup(marketWithNote("todo"), catalog = catalog) { before = blockers() }

        withSetup(marketWithNote("two\nlines"), catalog = catalog) { note ->
            errorCodesOn(note).size shouldBe 1
            blockers() shouldBe before
        }
    }
}
