package com.typewritermc.realm.formula

import com.typewritermc.authoring.CompletenessResult
import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.complete
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.LinkDefinition
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.library.Reuse
import com.typewritermc.library.ReuseOnceDefinition
import com.typewritermc.library.book
import com.typewritermc.library.connects
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.outlet
import com.typewritermc.library.required
import com.typewritermc.library.reuse
import com.typewritermc.library.title
import com.typewritermc.realm.testing.Blocker
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.blockers
import com.typewritermc.realm.testing.delete
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.undoReceipt
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.connected
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.catalog.completeTypeOf
import com.typewritermc.types.named
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.collections.shouldContainAll
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.RecordPayload
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId as SkirResourceId

/** What a creator reads about a use of a book that cannot be used like this, and about reaching into a reusable book. */
val UseFindingsTest by testSuite {
    /** A gate that shows whether it is open, a castle around it, and a city with a use of each and events on the gate. */
    fun city(gateUsesCastle: Boolean = false) =
        setup("uses") {
            library {
                val named = linkedMapOf<String, ResourceId>()
                val castle = books.idOf("castle")
                val gate =
                    books.book("gate") {
                        imports(Imports(books = listOf(BookImport(Ref(castle)))))
                        pages.staticPage("state") {
                            for (kept in listOf("open", "secret")) {
                                named[kept] =
                                    elements
                                        .variable<Unit, Int>(kept, ScalarKind.UNIT.use, intUse) {
                                            name(kept)
                                            holds(oneValue(intUse, Var.Value(0)))
                                        }.id
                            }
                        }
                        reuse(Reusable(shown = setOf(Ref(named.getValue("open")))))
                        pages.sequencePage("inside") {
                            val sequence = handle
                            val opening = elements.step("opening")
                            named["inlet"] =
                                this@book
                                    .points
                                    .inlet("open_it") {
                                        name("open_it")
                                        page = sequence
                                        placement = GraphPlacement()
                                        leadsTo = opening
                                    }.id
                            if (gateUsesCastle) {
                                named["castle in gate"] =
                                    elements.use("loop", com.typewritermc.setup.SetupHandle(castle)).id
                            }
                        }
                        handle
                    }
                books.book("castle") {
                    imports(Imports(books = listOf(BookImport(Ref(gate.id)))))
                    reuse(Reusable())
                    pages.sequencePage("court") { named["gate in castle"] = elements.use("its_gate", gate).id }
                }
                val plain = books.book("plain") { handle }
                books.book("city") {
                    imports(Imports(books = listOf(gate, plain).map { BookImport(Ref(it.id)) }))
                    pages.sequencePage("story") {
                        named["gate"] = elements.use("north", gate).id
                        named["plain"] = elements.use("not_reusable", plain).id
                        for (kept in listOf("open", "secret")) {
                            named["on $kept"] =
                                elements
                                    .variableEventEntry<Unit, Int>("on_$kept", ScalarKind.UNIT.use, intUse) {
                                        name("on_$kept")
                                        variable = com.typewritermc.setup.SetupHandle(named.getValue(kept))
                                    }.id
                        }
                    }
                }
                named
            }
        }

    test("only what a reusable book shows can be linked to from outside") {
        withSetup(city(), catalog = chainCatalog) { named ->
            errorCodesOn(named.getValue("on open").toSkir()).shouldBeEmpty()
            errorCodesOn(named.getValue("on secret").toSkir()) shouldContain "hidden_in_book"
        }
    }

    test("what is connected behind an outlet can read what that gives, while only the book itself links into it") {
        val links = listType(LinkDefinition.id.use())
        val content =
            setup("behind-outlet") {
                library {
                    val (outlet, gate) =
                        books.book("gate") {
                            reuse(Reusable())
                            pages.sequencePage("inside") {
                                val sequence = handle
                                this@book.points.outlet("opened") {
                                    name("opened")
                                    page = sequence
                                    placement = GraphPlacement()
                                    connects(Type(links))
                                }
                            } to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.id)))))
                        pages.sequencePage("story") {
                            val greeting = elements.step("greeting", inputs = mapOf("protagonist" to ProtagonistDefinition.id.use()))

                            fun use(
                                key: String,
                                behind: ResourceId,
                            ) = elements.use(key, gate, useOf(connected(outlet.id, links, listOf(Link(Ref(behind)))))).id
                            use("north", greeting.id) to use("south", outlet.id)
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { (north, south) ->
            settle()
            errorCodesOn(north.toSkir()).shouldBeEmpty()
            errorCodesOn(south.toSkir()) shouldContain "hidden_in_book"
        }
    }

    test("a book is used only when it is reusable, and only where something can connect to it") {
        withSetup(city(), catalog = chainCatalog) { named ->
            errorCodesOn(named.getValue("plain").toSkir()) shouldContain "book_not_reusable"
            errorCodesOn(named.getValue("gate").toSkir()).shouldBeEmpty()

            commit(delete(named.getValue("inlet").toSkir())).shouldBeCommitted()

            errorCodesOn(named.getValue("gate").toSkir()) shouldContain "use_out_of_place"
        }
    }

    test("a book in use that goes back to running once says so at its use, and one undo brings everything back") {
        val links = listType(LinkDefinition.id.use())
        val content =
            setup("back-to-once") {
                library {
                    val (inside, gate) =
                        books.book("gate") {
                            title("Gate")
                            val width =
                                pages.staticPage("state") {
                                    elements.definition<Int>("width", intUse) {
                                        name("width")
                                        value(Var.Value(3))
                                    }
                                }
                            reuse(Reusable(filled = listOf(FilledPerUse(Ref(width.id))), shown = setOf(Ref(width.id))))
                            pages.sequencePage("inside") {
                                val sequence = handle
                                val opened =
                                    this@book.points.outlet("opened") {
                                        name("opened")
                                        page = sequence
                                        placement = GraphPlacement()
                                        connects(Type(links))
                                    }
                                val open = elements.step("open", next = listOf(Link(Ref(opened.id))))
                                val inlet =
                                    this@book.points.inlet("open_it") {
                                        name("open_it")
                                        page = sequence
                                        placement = GraphPlacement()
                                        leadsTo = open
                                    }
                                listOf(width.id, opened.id, open.id, inlet.id).map { it.toSkir() }
                            } to handle
                        }
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.id)))))
                        pages.sequencePage("story") {
                            val given = useOf(filled(inside.first().toResourceId(), intUse, Var.Value(5)))
                            Triple(gate.id.toSkir(), elements.use("north", gate, given).id.toSkir(), inside)
                        }
                    }
                }
            }
        withSetup(content, catalog = chainCatalog) { (gate, use, inside) ->
            settle()
            errorsOn(use).shouldBeEmpty()
            val before = resources
            val foundInside = inside.flatMap(::errorsOn)

            val once = encoder.encode(ReuseOnceDefinition.id.use(), Reuse.Once)
            commit(EditIntent.createSetValue(at = ValueLocation.of(gate).field("reuse"), value = once)).shouldBeCommitted()
            settle()

            errorsOn(use).map { it.message } shouldContain
                "This uses the book \"Gate\", which runs by itself. Make that book reusable to use it here."
            inside.flatMap(::errorsOn) shouldBe foundInside
            inside.forEach { record(it) shouldBe before.getValue(it) }

            undo(history().first().id).undoReceipt()
            settle()

            resources shouldBe before
            errorsOn(use).shouldBeEmpty()
        }
    }

    /** A gate that two uses fill in, the first of which also connects its outlet to the inlet of the second. */
    val filledIn =
        setup("filled-in") {
            library {
                val links = listType(LinkDefinition.id.use())
                val (inside, gate) =
                    books.book("gate") {
                        val width =
                            pages.staticPage("state") {
                                elements.definition<Int>("width", intUse) {
                                    name("width")
                                    value(Var.Value(3))
                                }
                            }
                        reuse(Reusable(filled = listOf(FilledPerUse(Ref(width.id)))))
                        pages.sequencePage("inside") {
                            val sequence = handle
                            val outlet =
                                this@book.points.outlet("opened") {
                                    name("opened")
                                    page = sequence
                                    placement = GraphPlacement()
                                    connects(Type(links))
                                }
                            val open = elements.step("open", next = listOf(Link(Ref(outlet.id))))
                            val inlet =
                                this@book.points.inlet("open_it") {
                                    name("open_it")
                                    page = sequence
                                    placement = GraphPlacement()
                                    leadsTo = open
                                }
                            Triple(width.id, outlet.id, inlet.id)
                        } to handle
                    }
                val (width, outlet, inlet) = inside
                books.book("city") {
                    imports(Imports(books = listOf(BookImport(Ref(gate.id)))))
                    pages.sequencePage("story") {
                        val given = filled(width, intUse, Var.Value(5))
                        val south = elements.use("south", gate, useOf(given))
                        val behind = listOf(Link(Ref(south.id, inlet = inlet)))
                        val north = elements.use("north", gate, useOf(given, connected(outlet, links, behind)))
                        FilledIn(gate.id.toSkir(), width.toSkir(), inlet.toSkir(), north.id.toSkir(), south.id.toSkir())
                    }
                }
            }
        }

    test("each use of a book that runs by itself says only that, keeps what it filled in, and blocks publishing") {
        withSetup(filledIn, catalog = chainCatalog) { made ->
            val uses = listOf(made.north, made.south)
            uses.flatMap { errorCodesOn(it) }.shouldBeEmpty()
            val before = uses.map { record(it) }

            commit(made.runsByItself(this)).shouldBeCommitted()

            uses.map { errorCodesOn(it) } shouldBe uses.map { listOf("book_not_reusable") }
            uses.map { record(it) } shouldBe before
            blockers() shouldContainAll uses.map { Blocker(it.value, "book_not_reusable") }
        }
    }

    test("a value for something its book stopped asking for is named while that book is reusable") {
        withSetup(filledIn, catalog = chainCatalog) { made ->
            commit(made.asksForNothing(this)).shouldBeCommitted()

            errorCodesOn(made.south) shouldBe listOf("value_mismatch")
            errorsOn(made.south).single().primary shouldBe made.widthAt(made.south)
        }
    }

    test("a value for something that is gone is still named when its book runs by itself") {
        withSetup(filledIn, catalog = chainCatalog) { made ->
            commit(made.asksForNothing(this)).shouldBeCommitted()
            commit(delete(made.width)).shouldBeCommitted()
            commit(made.runsByItself(this)).shouldBeCommitted()

            errorCodesOn(made.south) shouldContainExactlyInAnyOrder listOf("book_not_reusable", "value_mismatch")
            errorsOn(made.south).single { it.code == "value_mismatch" }.primary shouldBe made.widthAt(made.south)
        }
    }

    test("a broken link inside a value is still named when its book runs by itself") {
        withSetup(filledIn, catalog = chainCatalog) { made ->
            commit(delete(made.inlet)).shouldBeCommitted()
            errorCodesOn(made.north) shouldContain "inlet_missing"

            commit(made.runsByItself(this)).shouldBeCommitted()

            errorCodesOn(made.north) shouldContainExactlyInAnyOrder listOf("book_not_reusable", "inlet_missing")
        }
    }

    test("a book cannot use itself through another one") {
        withSetup(city(gateUsesCastle = true), catalog = chainCatalog) { named ->
            errorCodesOn(named.getValue("gate in castle").toSkir()) shouldContain "book_uses_itself"
            errorCodesOn(named.getValue("castle in gate").toSkir()) shouldContain "book_uses_itself"
        }
    }

    test("a use has to fill in and connect what its book requires before it can be published") {
        val links = listType(LinkDefinition.id.use())
        val content =
            setup("required") {
                library {
                    val gate =
                        books.book("gate") {
                            val width =
                                pages.staticPage("state") {
                                    elements.definition<Int>("width", intUse) {
                                        name("width")
                                        value(Var.Value(3))
                                    }
                                }
                            reuse(Reusable(filled = listOf(FilledPerUse(Ref(width.id), required = true))))
                            pages.sequencePage("inside") {
                                val sequence = handle
                                this@book.points.outlet("opened") {
                                    name("opened")
                                    page = sequence
                                    placement = GraphPlacement()
                                    connects(Type(links))
                                    required(true)
                                } to width
                            } to handle
                        }
                    val (opened, width) = gate.first
                    books.book("city") {
                        imports(Imports(books = listOf(BookImport(Ref(gate.second.id)))))
                        pages.sequencePage("story") {
                            val filled = filled(width.id, intUse, Var.Value(5))
                            val behind = Link(Ref(elements.step("behind").id))
                            mapOf(
                                "bare" to useOf(),
                                "unconnected" to useOf(filled),
                                "emptied" to useOf(filled, connected(opened.id, links, emptyList<Link>())),
                                "unfilled" to useOf(connected(opened.id, links, listOf(behind))),
                                "ready" to useOf(filled, connected(opened.id, links, listOf(behind))),
                            ).mapValues { (key, given) -> elements.use(key, gate.second, given).id.toSkir() }
                        }
                    }
                }
            }

        withSetup(content, catalog = chainCatalog) { uses ->
            // A field that has nothing at all is unfinished, which no publication takes.
            val unfinished =
                views.read { view ->
                    uses.filterValues { use ->
                        val record = view.resources.getValue(use)
                        val type = checkNotNull(view.catalog.checked.completeTypeOf(use, record.configuration))
                        val value =
                            DataValue.named(
                                checkNotNull(type.use.named),
                                DataValue.RecordWrapper(RecordPayload(fields = record.fields)),
                            )
                        type.complete(value) is CompletenessResult.Unfinished
                    }
                }
            unfinished.keys shouldBe setOf("bare", "unconnected", "unfilled")
            uses.mapValues { errorCodesOn(it.value) }.filterValues { it.isNotEmpty() } shouldBe
                mapOf("emptied" to listOf("outlet_unconnected"))
        }
    }
}

/** What a test changes and reads of a [gate] and its two uses, [north] and [south]. */
private data class FilledIn(
    val gate: SkirResourceId,
    val width: SkirResourceId,
    val inlet: SkirResourceId,
    val north: SkirResourceId,
    val south: SkirResourceId,
) {
    fun runsByItself(realm: RealmFixture): EditIntent = reuse(realm.encoder.encode(ReuseOnceDefinition.id.use(), Reuse.Once))

    fun asksForNothing(realm: RealmFixture): EditIntent = reuse(realm.encoder.encode(ReusableDefinition.id.use(), Reusable()))

    fun widthAt(use: SkirResourceId): ValueLocation = ValueLocation.of(use).field(USE_VALUES).field(width.value)

    private fun reuse(value: DataValue): EditIntent =
        EditIntent.createSetValue(at = ValueLocation.of(gate).field("reuse"), value = value)
}
