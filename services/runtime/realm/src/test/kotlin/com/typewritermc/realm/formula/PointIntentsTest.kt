package com.typewritermc.realm.formula

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.elements.ElementDefinition
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.LinkDefinition
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.InletTargets
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.outlet
import com.typewritermc.library.reuse
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.Ref
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** What the realm notes on an inlet or outlet once something is linked to it. */
val PointIntentsTest by testSuite {
    test("the first link into an outlet decides what a use can connect there") {
        val content =
            setup("outlet-first") {
                library {
                    books.book("gate") {
                        reuse(Reusable())
                        pages.sequencePage("inside") {
                            val sequence = handle
                            val opened =
                                this@book.points.outlet("opened") {
                                    name("opened")
                                    page = sequence
                                    placement = GraphPlacement()
                                }
                            val unused =
                                this@book.points.outlet("unused") {
                                    name("unused")
                                    page = sequence
                                    placement = GraphPlacement()
                                }
                            val open = elements.step("open", next = listOf(Link(Ref(opened.id))))
                            Triple(opened.id.toSkir(), unused.id.toSkir(), open.id.toSkir())
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { (opened, unused, open) ->
            record(opened).field(CONNECTS) shouldBe DataValue.TypeUseWrapper(listType(LinkDefinition.id.use()))
            listOf(null, DataValue.NULL).contains(record(unused).field(CONNECTS)) shouldBe true
            readNow(InputsOf(unused)).map { it.name } shouldBe listOf("protagonist")

            commit(delete(open)).shouldBeCommitted()

            record(opened).field(CONNECTS) shouldBe DataValue.NULL
        }
    }

    test("an inlet led to something else keeps what links fill in under the same name and type") {
        val content =
            setup("inlet-led") {
                library {
                    lateinit var made: Map<String, ResourceId>
                    val gate =
                        books.book("gate") {
                            reuse(Reusable())
                            pages.sequencePage("inside") {
                                val sequence = handle
                                // A setup numbers the inputs of each entry, and this gives the amount a number that no other has.
                                val spare = listOf("who", "why").associateWith { textUse.nullable() }
                                val before = elements.step("before", inputs = spare + ("amount" to intUse))
                                val after = elements.step("after", inputs = mapOf("note" to textUse.nullable(), "amount" to intUse))
                                val other = elements.step("other", inputs = mapOf("note" to textUse.nullable(), "amount" to textUse))
                                val inlet =
                                    this@book.points.inlet("open_it") {
                                        name("open_it")
                                        page = sequence
                                        placement = GraphPlacement()
                                        leadsTo = before
                                    }
                                made =
                                    mapOf("before" to before, "after" to after, "other" to other, "inlet" to inlet)
                                        .mapValues { it.value.id.toSkir() }
                                inlet.id
                            } to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        pages.sequencePage("story") {
                            val use = elements.use("gate_7", gate.second)
                            val start =
                                elements.step(
                                    "start",
                                    inputs = mapOf("amount" to intUse),
                                    next = listOf(Link(Ref(use.id, inlet = gate.first))),
                                )
                            made + ("start" to start.id.toSkir())
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { made ->
            val (before, after, other) = listOf("before", "after", "other").map(made::getValue)
            val inlet = made.getValue("inlet")
            val start = made.getValue("start")
            settle()
            amountOf(before) shouldNotBe amountOf(after)
            errorCodesOn(start) shouldBe emptyList()

            commit(lead(inlet, after)).shouldBeCommitted()

            settle()
            errorCodesOn(start) shouldBe emptyList()

            commit(lead(inlet, before)).shouldBeCommitted()

            settle()
            errorCodesOn(start) shouldBe emptyList()

            commit(lead(inlet, other)).shouldBeCommitted()

            settle()
            errorCodesOn(start) shouldNotBe emptyList<String>()

            commit(lead(inlet, after)).shouldBeCommitted()

            settle()
            errorCodesOn(start) shouldBe emptyList()

            commit(delete(after)).shouldBeCommitted()
            commit(lead(inlet, before)).shouldBeCommitted()

            settle()
            errorCodesOn(start) shouldBe emptyList()
        }
    }
}

private const val CONNECTS = "connects"

private fun RealmFixture.amountOf(entry: ResourceId): String = readNow(InputsOf(entry)).single { it.name == "amount" }.key

/** Leads [inlet] to [target] instead. */
private fun lead(
    inlet: ResourceId,
    target: ResourceId,
): EditIntent {
    val endpoint = InletTargets.contract.first.id
    val led = DataValue.createLink(endpoint = endpoint, target = LinkTarget(resource = target, opposite = null, inlet = null))
    return EditIntent.createSetValue(
        at = ValueLocation.of(inlet).field("leadsTo"),
        value =
            DataValue.named(
                InletTargets.Inlet.Definition.id
                    .namedUse(listOf(ElementDefinition.id.use())),
                led,
            ),
    )
}
