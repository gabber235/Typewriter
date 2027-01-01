package com.typewritermc.realm.operation

import com.typewritermc.authoring.field
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.pages.NewReusableBook
import com.typewritermc.engine.pages.NewReusableBookDefinition
import com.typewritermc.engine.pages.UseBookDefinition
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.BookDefinition
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.OutletDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.operations.OperationInvocation
import com.typewritermc.operations.PreparationChoices
import com.typewritermc.operations.capability
import com.typewritermc.realm.formula.chainCatalog
import com.typewritermc.realm.formula.reading
import com.typewritermc.realm.formula.step
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorCodesOn
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.storedSource
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.literalValue
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.Ref
import com.typewritermc.types.toResourceIds
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.maps.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldNotContain
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.kernel.v1.resource_id.ResourceId

/** One gate of a castle that becomes a book of its own, with one use of it where the gate was. */
val BookFromSelectionTest by testSuite {
    val castle =
        setup("castle") {
            library {
                books.book("castle") {
                    title("Castle")
                    val named = linkedMapOf<String, ResourceId>()
                    pages.staticPage("state") {
                        for (kept in listOf("coins", "opened")) {
                            named[kept] =
                                elements
                                    .variable<Unit, Int>(kept, ScalarKind.UNIT.use, intUse) {
                                        name(kept)
                                        holds(oneValue(intUse, Var.Value(0)))
                                    }.id
                                    .toSkir()
                        }
                        for ((name, source) in listOf("width" to "5", "board" to "opened * 2", "purse" to "coins + 1")) {
                            named[name] =
                                elements
                                    .definition<Int>(name, intUse) {
                                        name(name)
                                        value(Var.Computed(Formula(source)))
                                    }.id
                                    .toSkir()
                        }
                    }
                    pages.sequencePage("main") {
                        val after = elements.step("after")
                        val gate =
                            elements.step(
                                "open_gate",
                                next = listOf(Link(Ref(after.id))),
                                condition = reading("width > coins"),
                                changes = "opened += 1",
                            )
                        val start = elements.step("start", next = listOf(Link(Ref(gate.id))))
                        named += mapOf("after" to after.id.toSkir(), "open_gate" to gate.id.toSkir(), "start" to start.id.toSkir())
                    }
                    named["Castle"] = handle.id.toSkir()
                    named
                }
            }
        }

    test("what a selection leaves behind works through the first use of the book it became") {
        withSetup(castle, catalog = chainCatalog) { named ->
            val before = resources.keys
            val made = turnIntoBook(named.getValue("open_gate"), named.getValue("opened"))
            commit(made.edit).shouldBeCommitted()

            fun made(type: TypeDefinitionId) = (resources - before).filterValues { it.configuration.definition == type }.keys.single()
            val (book, use) = made(BookDefinition.id) to made(UseBookDefinition.id)
            val (inlet, outlet) = made(InletDefinition.id) to made(OutletDefinition.id)
            made.selection shouldBe listOf(use)

            val drawn = views.read { it.links.values.groupBy({ link -> link.source }, { link -> link.target }) }
            drawn.getValue(named.getValue("start")).map { it.resource to it.inlet }.filter { it.first == use } shouldBe listOf(use to inlet)
            drawn.getValue(named.getValue("open_gate")).map { it.resource }.contains(outlet) shouldBe true
            drawn.getValue(use).map { it.resource }.contains(named.getValue("after")) shouldBe true
            drawn.getValue(book).map { it.resource }.contains(named.getValue("Castle")) shouldBe true
            storedSource(named.getValue("board")) shouldBe "north_gate.opened * 2"
            storedSource(named.getValue("purse")) shouldBe "coins + 1"

            settle()
            resources.keys
                .associateWith { errorCodesOn(it) }
                .filterValues { it.isNotEmpty() }
                .shouldBeEmpty()
        }
    }

    test("where a link goes in or out without a name, the new inlet or outlet has none either") {
        withSetup(castle, catalog = chainCatalog) { named ->
            for (entry in listOf("open_gate", "after")) commit(rename(named.getValue(entry), "")).shouldBeCommitted()
            val before = resources.keys
            commit(turnIntoBook(named.getValue("open_gate"), named.getValue("opened")).edit).shouldBeCommitted()

            val made =
                (resources - before)
                    .filterValues {
                        it.configuration.definition in
                            setOf(
                                InletDefinition.id,
                                OutletDefinition.id,
                            )
                    }.keys
            made.map { record(it).field("name") } shouldBe List(2) { DataValue.StringValueWrapper("") }
        }
    }

    test("a creator is told what goes over the edge of the selection, and nothing is saved before they agree") {
        withSetup(castle, catalog = chainCatalog) { named ->
            val before = resources
            val consequence = checkNotNull(turnIntoBook(named.getValue("open_gate"), named.getValue("opened")).consequence)
            val told = (consequence.readFirst.literalValue() as DataValue.StringValueWrapper).value

            told shouldContain "Goes along, because nothing else reads it: width."
            told shouldContain "Filled in for each use: width."
            told shouldContain "read as north_gate.opened: opened."
            told shouldContain "Inlets: open_gate."
            told shouldContain "Outlets: after."
            told shouldContain "Stays in Castle, which Gate imports: coins."
            resources shouldBe before
        }
    }

    test("the condition of a link that leaves stays inside, so every way through one outlet goes on as it did") {
        withSetup(keep("opened(victim) > 1"), catalog = chainCatalog) { named ->
            // No event leads to these steps, so some of their formulas have no player, before and after.
            fun errors() =
                resources.keys
                    .associateWith { id ->
                        errorsOn(id).map { it.code to it.message }
                    }.filterValues { it.isNotEmpty() }
            settle()
            val before = resources.keys
            val known = errors()
            val moved = listOf("open", "close", "opened").map(named::getValue)
            commit(turnIntoBook(*moved.toTypedArray()).edit).shouldBeCommitted()
            settle()

            errors() shouldBe known
            val use = (resources - before).filterValues { it.configuration.definition == UseBookDefinition.id }.keys.single()
            record(use).toString() shouldNotContain "opened > 2"
        }
    }

    test("a formula that cannot name a use the way it is written is refused with that formula") {
        for (written in listOf("victim.opened > 1", "opened.all.size > 1")) {
            withSetup(keep(written), catalog = chainCatalog) { named ->
                val moved = listOf("open", "close", "opened").map(named::getValue)
                shouldThrow<IllegalArgumentException> { turnIntoBook(*moved.toTypedArray()) }.message shouldContain written
            }
        }
    }

    test("the first use needs a name that nothing else in the book has") {
        withSetup(castle, catalog = chainCatalog) { named ->
            for (name in listOf(" ", "coins")) {
                shouldThrow<IllegalArgumentException> { turnIntoBook(named.getValue("open_gate"), named.getValue("opened"), name = name) }
            }
        }
    }
}

/** A gate that opens for one player, with two ways on to one entry of which one has a condition of its own. */
private fun keep(guard: String) =
    setup("keep") {
        library {
            books.book("keep") {
                val named = linkedMapOf<String, ResourceId>()
                pages.staticPage("state") {
                    named["opened"] =
                        elements
                            .variable<Protagonist, Int>("opened", ProtagonistDefinition.id.use(), intUse) {
                                name("opened")
                                keys(perPlayer)
                                holds(oneValue(intUse, Var.Value(0)))
                            }.id
                            .toSkir()
                }
                pages.sequencePage("main") {
                    val after = elements.step("after")
                    val often = Link(Ref(after.id), condition = reading("opened > 2"))
                    val open = elements.step("open", next = listOf(often))
                    val close = elements.step("close", next = listOf(Link(Ref(after.id))), changes = "opened += 1")
                    val victim = mapOf("victim" to ProtagonistDefinition.id.use())
                    elements.step("guard", inputs = victim, condition = reading(guard))
                    named += mapOf("after" to after.id.toSkir(), "open" to open.id.toSkir(), "close" to close.id.toSkir())
                }
                named
            }
        }
    }

private suspend fun RealmFixture.turnIntoBook(
    vararg selected: ResourceId,
    name: String = "north_gate",
): OperationPreparationResult.Preview {
    val capability =
        views.read { root ->
            root.catalog.operations.operations
                .single { it.definition.presentation.label == "Turn into a reusable book" }
                .definition.id.capability
        }
    val input = encoder.encode(NewReusableBookDefinition.id.use(), NewReusableBook(title = "Gate", name = name))
    val prepared =
        ResourceOperationRuntime(views).prepare(
            OperationInvocation("gate", selected.toList().toResourceIds()),
            generation,
            capability,
            WorkingObservation(views.read { it.observationId }),
            input,
            PreparationChoices(),
        )
    if (prepared is OperationPreparationResult.Failed) throw prepared.cause
    return prepared.shouldBeInstanceOf<OperationPreparationResult.Preview>()
}
