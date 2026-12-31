package com.typewritermc.testing.example

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.LinkDefinition
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.Definition
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.useBook
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.values
import com.typewritermc.extensions.basic.entries.sequence.actions.message
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.events.PlayerChat
import com.typewritermc.extensions.basic.events.PlayerChatDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.library.Book
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Inlet
import com.typewritermc.library.Outlet
import com.typewritermc.library.Reusable
import com.typewritermc.library.book
import com.typewritermc.library.color
import com.typewritermc.library.connects
import com.typewritermc.library.icon
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.name
import com.typewritermc.library.outlet
import com.typewritermc.library.reuse
import com.typewritermc.library.title
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.searches.name
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.testkit.setup.connected
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Color
import com.typewritermc.types.Icon
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.Type
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.TypeUse

/**
 * A gate that asks for a toll, built once in a book of its own, and the town walls with two uses of it: one with the price
 * of the book and one with its own.
 */
internal fun SetupList<Book>.tollGates() {
    val ways = StandardTypes.list.use(listOf(LinkDefinition.id.use()))
    val gate =
        book("toll-gate") {
            title("Toll gate")
            icon(Icon.Iconify("material-symbols:gate"))
            color(Color(0xff00838fu))
            val price =
                pages.staticPage("prices") {
                    name("Prices")
                    elements.definition<Int>("price", wholeNumber) {
                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                        name("gate_price")
                        value(Var.Value(2))
                        handle
                    }
                }
            reuse(Reusable(filled = listOf(FilledPerUse(Ref(price.id), required = false))))
            pages.sequencePage("passing") {
                name("Passing the gate")
                val sequence = handle
                val passed =
                    this@book.points.outlet("passed") {
                        name("passed")
                        page = sequence
                        placement = GraphPlacement(x = 10, y = 0, width = 4)
                        connects(Type(ways))
                        handle
                    }
                val ask =
                    elements.simpleMessageActionEntry("ask") {
                        placement = GraphPlacement(x = 5, y = 0, width = 4)
                        name("asks_for_the_toll")
                        triggers(listOf(Link(Ref(passed.id))))
                        val named = mapOf("gate_price" to price.id.toSkir())
                        message(Var.Computed(boundFormula("\"That is \${gate_price} coins.\"", named)))
                        handle
                    }
                val arrive =
                    this@book.points.inlet("arrive") {
                        name("arrive")
                        page = sequence
                        placement = GraphPlacement(x = 0, y = 0, width = 4)
                        leadsTo = ask
                        handle
                    }
                Gate(this@book.handle, price, arrive, passed)
            }
        }
    book("town-walls") {
        title("The town walls")
        icon(Icon.Iconify("material-symbols:fort"))
        color(Color(0xff5d4037u))
        imports(Imports(books = listOf(BookImport(Ref(gate.book.id)))))
        pages.sequencePage("gates") {
            name("The two gates")
            val nod =
                elements.simpleActionEntry("inside") {
                    placement = GraphPlacement(x = 10, y = 0, width = 4)
                    name("the_guard_nods")
                    triggers(emptyList())
                    handle
                }
            val north =
                elements.useBook<Any>("north", TypeUse.UNKNOWN) {
                    placement = GraphPlacement(x = 5, y = 0, width = 4)
                    name("north_gate")
                    book = gate.book
                    values(
                        useOf(
                            filled(gate.price.id, wholeNumber, Var.Value(5)),
                            connected(gate.passed.id, ways, listOf(linkTo(nod))),
                        ),
                    )
                    handle
                }
            val south =
                elements.useBook<Any>("south", TypeUse.UNKNOWN) {
                    placement = GraphPlacement(x = 5, y = 3, width = 4)
                    name("south_gate")
                    book = gate.book
                    values(useOf())
                    handle
                }
            for ((index, at) in listOf("north" to north, "south" to south).withIndex()) {
                elements.eventEntry<PlayerChat>("calls ${at.first}", PlayerChatDefinition.id.use()) {
                    placement = GraphPlacement(x = 0, y = 3 * index, width = 4)
                    name("calls_at_the_${at.first}_gate")
                    condition(Var.Computed(Formula("event.message.contains(\"${at.first}\")")))
                    triggers(listOf(Link(Ref(at.second.id, inlet = gate.arrive.id))))
                }
            }
        }
    }
}

/** What the toll gate gives whoever uses it: the [book], the [price] a use can fill in, and where a chain comes in and goes on. */
private class Gate(
    val book: SetupHandle<Book>,
    val price: SetupHandle<Definition<Int>>,
    val arrive: SetupHandle<Inlet>,
    val passed: SetupHandle<Outlet>,
)
