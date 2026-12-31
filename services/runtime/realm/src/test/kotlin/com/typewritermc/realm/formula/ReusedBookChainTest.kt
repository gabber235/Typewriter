package com.typewritermc.realm.formula

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.Event_startHandler
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.LinkDefinition
import com.typewritermc.engine.events.complete
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.after
import com.typewritermc.engine.events.testing.originOf
import com.typewritermc.engine.events.testing.plainSource
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.pages.UseBook
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.events.Param
import com.typewritermc.events.Triggered
import com.typewritermc.events.TriggeredEvent
import com.typewritermc.events.ruleType
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.TriggeredRandomGateEntry_pickLinksHandler
import com.typewritermc.extensions.basic.entries.sequence.actions.WeightedLink
import com.typewritermc.extensions.basic.entries.sequence.actions.links
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.randomGateEntry
import com.typewritermc.formula.Var
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.connects
import com.typewritermc.library.gives
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.outlet
import com.typewritermc.library.reuse
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningEventShape
import com.typewritermc.testkit.setup.connected
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.Type
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import java.util.concurrent.CopyOnWriteArrayList

/** A chain that goes into three uses of one book, through the same inlet and out behind each in its own way. */
val ReusedBookChainTest by testSuite {
    test("a chain enters each use through its inlet, reads what that use filled in and goes on behind its own outlet") {
        val links = listType(LinkDefinition.id.use())
        val content =
            setup("reused-chain") {
                library {
                    val gate =
                        books.book("gate") {
                            val shut =
                                pages.staticPage("state") {
                                    elements.definition<Boolean>("shut", booleanUse) {
                                        name("shut")
                                        value(Var.Value(false))
                                    }
                                }
                            reuse(Reusable(filled = listOf(FilledPerUse(Ref(shut.id), required = false))))
                            pages.sequencePage("inside") {
                                val sequence = handle
                                val opened =
                                    this@book.points.outlet("opened") {
                                        name("opened")
                                        page = sequence
                                        placement = GraphPlacement()
                                        gives(emptyList())
                                        connects(Type(links))
                                    }
                                val open =
                                    elements.step(
                                        "open",
                                        next = listOf(Link(Ref(opened.id))),
                                        condition = Var.Computed(boundFormula("not shut", mapOf("shut" to shut.id.toSkir()))),
                                    )
                                val inlet =
                                    this@book.points.inlet("open_it") {
                                        name("open_it")
                                        page = sequence
                                        placement = GraphPlacement()
                                        leadsTo = open
                                    }
                                listOf(inlet.id, opened.id, shut.id)
                            } to handle
                        }
                    val (inlet, opened, shut) = gate.first
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        pages.sequencePage("story") {
                            fun use(
                                key: String,
                                isShut: Boolean,
                            ): SetupHandle<UseBook<Any>> {
                                val behind = elements.step("behind $key")
                                val given = connected(opened, links, listOf(Link(Ref(behind.id))))
                                val filled = filled(shut, booleanUse, Var.Value(true))
                                return elements.use(key, gate.second, if (isShut) useOf(given, filled) else useOf(given))
                            }
                            val gates = listOf(use("north", isShut = false), use("south", isShut = true), use("east", isShut = false))
                            elements.happening("start", next = gates.map { Link(Ref(it.id, inlet = inlet)) })
                        }
                    }
                }
            }

        stepsAfterHappening(content) shouldContainExactlyInAnyOrder listOf("open", "behind north", "open", "behind east")
    }

    test("a chain of a book that runs by itself passes an inlet and ends at an outlet") {
        val content =
            setup("points-in-plain-book") {
                library {
                    books.book("gate") {
                        pages.sequencePage("inside") {
                            val sequence = handle
                            val opened =
                                this@book.points.outlet("opened") {
                                    name("opened")
                                    page = sequence
                                    placement = GraphPlacement()
                                    connects(Type(listType(LinkDefinition.id.use())))
                                }
                            val beside = elements.step("beside")
                            val open = elements.step("open", next = listOf(Link(Ref(opened.id)), Link(Ref(beside.id))))
                            this@book.points.inlet("open_it") {
                                name("open_it")
                                page = sequence
                                placement = GraphPlacement()
                                leadsTo = open
                            }
                            elements.happening("start", next = listOf(Link(Ref(open.id))))
                        }
                    }
                }
            }

        stepsAfterHappening(content) shouldContainExactlyInAnyOrder listOf("open", "beside")
    }

    test("what is in a use runs only while the condition of its book and that of every book around it hold") {
        val links = listType(LinkDefinition.id.use())
        val content =
            setup("reused-conditions") {
                library {
                    val gate =
                        books.book("gate") {
                            val shut =
                                pages.staticPage("state") {
                                    elements.definition<Boolean>("shut", booleanUse) {
                                        name("shut")
                                        value(Var.Value(false))
                                    }
                                }
                            reuse(Reusable(filled = listOf(FilledPerUse(Ref(shut.id), required = false))))
                            condition(Var.Computed(boundFormula("not shut", mapOf("shut" to shut.id.toSkir()))))
                            pages.sequencePage("inside") {
                                val sequence = handle
                                val opened =
                                    this@book.points.outlet("opened") {
                                        name("opened")
                                        page = sequence
                                        placement = GraphPlacement()
                                        connects(Type(links))
                                    }
                                elements.happening("alarm", next = listOf(Link(Ref(elements.step("rang").id)), Link(Ref(opened.id))))
                                opened.id to shut.id
                            } to handle
                        }
                    val (opened, shut) = gate.first
                    for ((town, isOpen) in listOf("lively" to true, "deserted" to false)) {
                        books.book(town) {
                            imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                            condition(Var.Value(isOpen))
                            pages.sequencePage("story") {
                                for (isShut in listOf(true, false)) {
                                    val behind = elements.step("behind $town, shut $isShut")
                                    val given = connected(opened, links, listOf(Link(Ref(behind.id))))
                                    val filled = filled(shut, booleanUse, Var.Value(isShut))
                                    elements.use("$town $isShut", gate.second, useOf(given, filled))
                                }
                            }
                        }
                    }
                }
            }

        stepsAfterHappening(content) shouldContainExactlyInAnyOrder listOf("rang", "behind lively, shut false")
    }

    test("a random gate that picks an outlet goes on through everything that hangs behind it") {
        val several = listType(LinkDefinition.id.use())
        val content =
            setup("reused-draw") {
                library {
                    val gate =
                        books.book("gate") {
                            reuse(Reusable())
                            pages.sequencePage("inside") {
                                val sequence = handle
                                val opened =
                                    this@book.points.outlet("opened") {
                                        name("opened")
                                        page = sequence
                                        placement = GraphPlacement()
                                        gives(emptyList())
                                        connects(Type(several))
                                    }
                                val draw =
                                    elements.randomGateEntry("draw") {
                                        name("draw")
                                        links(listOf(WeightedLink(Link(Ref(opened.id)))))
                                    }
                                elements.happening("alarm", next = listOf(Link(Ref(draw.id))))
                                opened.id
                            } to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        pages.sequencePage("story") {
                            val behind = listOf("horn", "bell").map { Link(Ref(elements.step(it).id)) }
                            elements.use("north", gate.second, useOf(connected(gate.first, several, behind)))
                        }
                    }
                }
            }

        stepsAfterHappening(content) shouldContainExactlyInAnyOrder listOf("horn", "bell")
    }
}

/** The name of every step that one happening in [content] reaches. */
private suspend fun stepsAfterHappening(content: Setup<*>): List<String> {
    val alex = protagonist("alex")
    val steps = CopyOnWriteArrayList<String>()
    val going =
        after(TriggeredEvent::class, Param.Triggered(SimpleActionEntry::class.ruleType())) { _, values ->
            @Suppress("UNCHECKED_CAST")
            val step = values.single() as Triggered<SimpleActionEntry>
            steps += step.event.entry.name
            step.complete()
        }
    withSetup(content, catalog = chainCatalog) {
        settle()
        val happening = plainSource(FixtureHappening::class)
        val rules = arrayOf(Event_startHandler(), TriggeredRandomGateEntry_pickLinksHandler(), going)
        EventHarness(happening, FixtureHappeningEventShape(), *rules).use { events ->
            events.publish(publishToEngine().content)
            happening.fire(FixtureHappening(alex), originOf(alex))
            repeat(4) { events.tick() }
        }
    }
    return steps
}
