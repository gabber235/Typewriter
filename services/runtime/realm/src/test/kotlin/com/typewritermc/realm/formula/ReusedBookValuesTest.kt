package com.typewritermc.realm.formula

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.GraphPlacementDefinition
import com.typewritermc.authoring.field
import com.typewritermc.authoring.height
import com.typewritermc.authoring.of
import com.typewritermc.authoring.patch
import com.typewritermc.authoring.width
import com.typewritermc.authoring.x
import com.typewritermc.authoring.y
import com.typewritermc.configurations.ConfigurationScope
import com.typewritermc.configurations.configured
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.originOf
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.values.testing.TestRows
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.configuration
import com.typewritermc.events.ruleType
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntryDefinition
import com.typewritermc.formula.Var
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.reuse
import com.typewritermc.realm.edit.layer
import com.typewritermc.realm.testing.FormulaPageBuilder
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningEventShape
import com.typewritermc.testing.routes.FixtureLoot
import com.typewritermc.testing.routes.FixtureLootDefinition
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.functionUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.util.concurrent.CopyOnWriteArrayList

/** What each use of one book gives, when it does not simply stand in the book. */
val ReusedBookValuesTest by testSuite {
    test("what a function of a use gives is worked out in that use, however deep a formula sits in it") {
        val named = linkedMapOf<String, ResourceId>()
        val content =
            setup("reused-function") {
                library {
                    val gate =
                        books.book("gate") {
                            pages.staticPage("state") {
                                val place = elements.definition<Int>("place", intUse) { value(Var.Value(1)) }
                                named["place"] = place.id.toSkir()
                                named["loot"] =
                                    elements
                                        .definition<FixtureLoot>("loot", FixtureLootDefinition.id.use()) {
                                            name("loot")
                                            value(Var.Value(FixtureLoot(gold = Var.Computed(boundFormula("place", named)))))
                                        }.id
                                        .toSkir()
                                with(FormulaPageBuilder(elements, named)) {
                                    val type = functionUse(result = FixtureLootDefinition.id.use())
                                    named["details"] = formula("details", type, "loot")
                                }
                                this@book.reuse(
                                    Reusable(
                                        filled = listOf(FilledPerUse(Ref(place.id), required = false)),
                                        shown = setOf(Ref(named.getValue("details").toResourceId())),
                                    ),
                                )
                                place.id
                            } to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        pages.sequencePage("gates") {
                            val given = useOf(filled(gate.first, intUse, Var.Value(10)))
                            named["north"] = elements.use("north", gate.second, given).id.toSkir()
                        }
                        pages.staticPage("signs") {
                            named["sign"] =
                                elements
                                    .definition<Int>("sign", intUse) {
                                        name("sign")
                                        value(Var.Computed(boundFormula("north.details().gold", named)))
                                    }.id
                                    .toSkir()
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) {
            settle()
            val at = ValueLocation.of(named.getValue("sign")).field("value")
            publishToEngine().execution.withStoredRows(now = null, stored = TestRows()).read(at) shouldBe 10
        }
    }

    test("a style set on the using book counts for each use in it, and one set on a use only for that one") {
        val style = SimpleActionEntryDefinition.configured(GraphPlacementDefinition)
        val content =
            setup("reused-style") {
                library {
                    val gate =
                        books.book("gate") {
                            reuse(Reusable())
                            pages.sequencePage("inside") {
                                val sequence = handle
                                val open = elements.step("open")
                                this@book
                                    .points
                                    .inlet("open_it") {
                                        name("open_it")
                                        page = sequence
                                        placement = GraphPlacement()
                                        leadsTo = open
                                    }.id
                            } to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        val south =
                            pages.sequencePage("story") {
                                val gates = listOf("north", "south").map { elements.use(it, gate.second) }
                                elements.happening("start", next = gates.map { Link(Ref(it.id, inlet = gate.first)) })
                                gates.last().id.toSkir()
                            }
                        handle.id.toSkir() to south
                    }
                }
            }
        val alex = protagonist("alex")
        val seen = CopyOnWriteArrayList<Int>()
        val going =
            after(TriggeredEvent::class, Param.Triggered(SimpleActionEntry::class.ruleType())) { _, values ->
                @Suppress("UNCHECKED_CAST")
                val step = values.single() as Triggered<SimpleActionEntry>
                seen += step.configuration(style).x()
                step.complete()
            }
        withSetup(content, catalog = chainCatalog.copy(uses = mapOf("style" to style))) { (city, south) ->
            val base =
                GraphPlacementDefinition.patch {
                    x(1)
                    y(1)
                    width(1)
                    height(1)
                }
            commit(*layer("base", ConfigurationScope.Realm, GraphPlacementDefinition, base).toTypedArray()).shouldBeCommitted()
            for ((target, x) in listOf(city to 4, south to 9)) {
                val scope = ConfigurationScope.Targeted(setOf(Ref(target.toResourceId())))
                commit(*layer("x $x", scope, GraphPlacementDefinition, GraphPlacementDefinition.patch { x(x) }).toTypedArray())
                    .shouldBeCommitted()
            }
            settle()
            val happening = plainSource(FixtureHappening::class)
            EventHarness(happening, FixtureHappeningEventShape(), Event_startHandler(), going).use { events ->
                events.publish(publishToEngine().content)
                happening.fire(FixtureHappening(alex), originOf(alex))
                repeat(3) { events.tick() }
            }
        }

        seen shouldContainExactlyInAnyOrder listOf(4, 9)
    }
}
