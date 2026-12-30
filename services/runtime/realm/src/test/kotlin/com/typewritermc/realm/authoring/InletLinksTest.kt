package com.typewritermc.realm.authoring

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.LinkDefinition
import com.typewritermc.engine.pages.UseBook
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.values
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.Inlet
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.outlet
import com.typewritermc.library.reuse
import com.typewritermc.realm.collection.readLinkTargets
import com.typewritermc.realm.formula.chainCatalog
import com.typewritermc.realm.formula.step
import com.typewritermc.realm.formula.use
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toSkir
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldNotContain
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ValueLocation

/** Where a link into the inlet of a use leads, and what a creator reads when it leads nowhere. */
val InletLinksTest by testSuite {
    val content =
        setup("inlet-links") {
            library {
                val gate =
                    books.book("gate") {
                        reuse(Reusable())
                        val opening = pages.sequencePage("inside") { handle to elements.step("open_gate") }
                        val inlet =
                            points.inlet("open_it") {
                                name("open_it")
                                page = opening.first
                                placement = GraphPlacement()
                                leadsTo = opening.second
                            }
                        val outlet =
                            points.outlet("opened") {
                                name("opened")
                                page = opening.first
                                placement = GraphPlacement()
                            }
                        Triple(handle, opening.second, inlet to outlet)
                    }
                books.book("city") {
                    imports(Imports(books = listOf(BookImport(Ref(gate.first.id)))))
                    pages.sequencePage("story") {
                        val use = elements.use("gate_7", gate.first)
                        val start = elements.step("start", next = listOf(Link(into(use, gate.third.first))))
                        mapOf(
                            "use" to use.id,
                            "start" to start.id,
                            "inlet" to gate.third.first.id,
                            "opened" to gate.third.second.id,
                            "open_gate" to gate.second.id,
                        )
                    }
                }
            }
        }

    test("a link through an inlet fits when what the inlet leads to does, and breaks when the inlet is gone") {
        withSetup(content, catalog = chainCatalog) { made ->
            errorCodesOn(made.getValue("start").toSkir()).shouldBeEmpty()

            commit(delete(made.getValue("inlet").toSkir())).shouldBeCommitted()

            errorCodesOn(made.getValue("start").toSkir()) shouldContain "inlet_missing"
        }
    }

    test("a link is offered a use through its inlet, and an outlet only in the book that has it") {
        withSetup(content, catalog = chainCatalog) { made ->
            fun offered(entry: String) =
                views.capture().use { lease ->
                    val link = LinkTargetCollection(link = newLinkOf(made.getValue(entry).toSkir()), collection = null)
                    lease.root.readLinkTargets(link, search = "", from = 0, limit = 50).targets
                }

            offered("start") shouldContain made.getValue("use").toSkir()
            offered("start") shouldNotContain made.getValue("opened").toSkir()
            offered("open_gate") shouldContain made.getValue("opened").toSkir()
        }
    }

    test("an inlet that leads to nothing any more breaks the links into it") {
        withSetup(content, catalog = chainCatalog) { made ->
            commit(delete(made.getValue("open_gate").toSkir())).shouldBeCommitted()

            errorCodesOn(made.getValue("start").toSkir()) shouldContain "inlet_leads_nowhere"
        }
    }
}

/** Where a link of [entry] that nothing stores yet says what it leads to. */
private fun newLinkOf(entry: skirout.kernel.v1.resource_id.ResourceId): ValueLocation =
    ValueLocation
        .of(entry)
        .field("triggers")
        .item(ItemId(value = "not-written-yet"))
        .field("to")

private fun <E : com.typewritermc.types.RelationshipEndpoint<*, *>, T : com.typewritermc.types.Resource> into(
    use: SetupHandle<UseBook<Any>>,
    inlet: SetupHandle<Inlet>,
): Ref<E, T> = Ref(use.id, inlet = inlet.id)
