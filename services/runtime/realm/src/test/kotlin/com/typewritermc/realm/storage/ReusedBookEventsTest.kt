package com.typewritermc.realm.storage

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.runsWhen
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.events.RunsWhen
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Var
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.toldOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookImport
import com.typewritermc.library.FilledPerUse
import com.typewritermc.library.Imports
import com.typewritermc.library.Reusable
import com.typewritermc.library.ReusableDefinition
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.imports
import com.typewritermc.library.inlet
import com.typewritermc.library.library
import com.typewritermc.library.name
import com.typewritermc.library.reuse
import com.typewritermc.library.title
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.formula.use
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.OverrideInForce
import com.typewritermc.stored.ServerRun
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.TellOverrides
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.ToldValue
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.BuyFixture
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testkit.setup.filled
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.Ref
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

private val GUARD = Protagonist(PrincipalId("minecraft", "guard"))
private val LOBBY = ServerRun(Engine(EngineId("lobby")), "first")

private fun SetupList<Variable<Unit, Int>>.counter(
    key: String,
    start: Var<Int, DefinitionScope>,
): ResourceId =
    variable<Unit, Int>(key, ScalarKind.UNIT.use, intUse) {
        name(key)
        holds(oneValue(intUse, start))
    }.id.toSkir()

/**
 * A town with two gates of one book, which both count what happens to them and to the coins of the town. The book was made
 * from what [first] took the place of.
 */
private suspend fun town(
    first: String? = null,
    body: suspend Town.() -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
    lateinit var gates: Reusable
    val content =
        setup("two-gates") {
            library {
                books.book("town") {
                    pages.staticPage("purse") { named["coins"] = elements.counter("coins", Var.Value(0)) }
                    pages.sequencePage("market") {
                        named["earn"] =
                            elements
                                .eventEntry<FixtureHappening>("earn", FixtureHappeningDefinition.id.use()) {
                                    name("earn")
                                    changes(Var.Computed(boundFormula("coins += 1", named)))
                                }.id
                                .toSkir()
                    }
                }
                val town = books.idOf("town")
                val gate =
                    books.book("gate") {
                        title("Gate")
                        imports(Imports(books = listOf(BookImport(Ref(town)))))
                        val start =
                            pages.staticPage("state") {
                                val start = elements.definition<Int>("start", intUse) { value(Var.Value(1)) }
                                named["start"] = start.id.toSkir()
                                named["opened"] = elements.counter("opened", Var.Computed(boundFormula("start", named)))
                                named["rung"] = elements.counter("rung", Var.Value(0))
                                named["paid"] = elements.counter("paid", Var.Value(0))
                                named["greeted"] = elements.counter("greeted", Var.Value(0))
                                named["tolled"] = elements.counter("tolled", Var.Value(0))
                                named["visits"] =
                                    elements
                                        .variable<Protagonist, Int>("visits", ProtagonistDefinition.id.use(), intUse) {
                                            name("visits")
                                            keys(perPlayer)
                                            holds(oneValue(intUse, Var.Value(0)))
                                        }.id
                                        .toSkir()
                                start
                            }
                        gates =
                            Reusable(
                                filled = listOf(FilledPerUse(Ref(start.id), required = false)),
                                shown = setOf(Ref(named.getValue("opened").toResourceId())),
                            )
                        reuse(gates)
                        val toll =
                            pages.manifestPage("overrides") {
                                elements.overrideEntry<Int>("toll", intUse) {
                                    name("toll")
                                    variable = SetupHandle(named.getValue("coins").toResourceId())
                                    during(Var.Value(true))
                                    result(Var.Value(5))
                                }
                            }
                        named["toll"] = toll.id.toSkir()
                        pages.sequencePage("events") {
                            elements.variableEventEntry<Unit, Int>("on toll", ScalarKind.UNIT.use, intUse) {
                                name("on toll")
                                variable = SetupHandle(named.getValue("coins").toResourceId())
                                runsWhen(RunsWhen.OverrideBegins(Ref(toll.id)))
                                changes(Var.Computed(boundFormula("tolled += 1", named)))
                            }
                            named["open"] =
                                elements
                                    .eventEntry<FixtureHappening>("open", FixtureHappeningDefinition.id.use()) {
                                        name("open")
                                        changes(Var.Computed(boundFormula("opened += 1", named)))
                                    }.id
                                    .toSkir()
                            named["visit"] =
                                elements
                                    .eventEntry<FixtureHappening>("visit", FixtureHappeningDefinition.id.use()) {
                                        name("visit")
                                        changes(Var.Computed(boundFormula("visits(event.protagonist) += 1", named)))
                                    }.id
                                    .toSkir()
                            elements.variableEventEntry<Protagonist, Int>("on visits", ProtagonistDefinition.id.use(), intUse) {
                                name("on visits")
                                variable = SetupHandle(named.getValue("visits").toResourceId())
                                changes(Var.Computed(boundFormula("greeted += 1", named)))
                            }
                            // A use can only stand on a page of a kind that something can connect on.
                            val sequence = handle
                            this@book.points.inlet("open_it") {
                                name("open_it")
                                page = sequence
                                placement = GraphPlacement()
                                leadsTo = SetupHandle(named.getValue("open").toResourceId())
                            }
                            for ((followed, tally) in listOf("opened" to "rung", "coins" to "paid")) {
                                elements.variableEventEntry<Unit, Int>("on $followed", ScalarKind.UNIT.use, intUse) {
                                    name("on $followed")
                                    variable = SetupHandle(named.getValue(followed).toResourceId())
                                    changes(Var.Computed(boundFormula("$tally += value", named)))
                                }
                            }
                        }
                        handle to start.id
                    }
                named["Gate"] = gate.first.id.toSkir()
                books.book("ruin") {
                    imports(Imports(books = listOf(BookImport(Ref(gate.first.id)))))
                    condition(Var.Value(false))
                    pages.sequencePage("rubble") { named["fallen"] = elements.use("fallen", gate.first).id.toSkir() }
                }
                books.book("quarter") {
                    imports(Imports(books = listOf(BookImport(Ref(gate.first.id)))))
                    pages.sequencePage("gates") {
                        named["north"] = elements.use("north", gate.first, useOf(filled(gate.second, intUse, Var.Value(10)))).id.toSkir()
                        named["south"] = elements.use("south", gate.first).id.toSkir()
                    }
                    pages.staticPage("watch") {
                        for (kept in listOf("busy", "last", "northern")) named[kept] = elements.counter(kept, Var.Value(0))
                    }
                    pages.sequencePage("alarms") {
                        elements.variableEventEntry<Unit, Int>("on any gate", ScalarKind.UNIT.use, intUse) {
                            name("on any gate")
                            variable = SetupHandle(named.getValue("opened").toResourceId())
                            changes(
                                Var.Computed(
                                    boundFormula(
                                        "busy = Gate.all.count { it.opened > 1 }\nlast = gate.opened\nnorthern = north.opened",
                                        named,
                                    ),
                                ),
                            )
                        }
                    }
                }
            }
        }
    withSetup(content, catalog = routeFixtureCatalog) {
        if (first != null) {
            val made = encoder.encode(ReusableDefinition.id.use(), gates.copy(first = named.getValue(first).toResourceId()))
            commit(
                EditIntent.createSetValue(at = ValueLocation.of(named.getValue("Gate")).field("reuse"), value = made),
            ).shouldBeCommitted()
        }
        settle()
        val published = publishToEngine().execution
        val active = routeFixtureCatalog.activate("reused-book-events")
        active.owner.use {
            active.lease.use { lease ->
                storedDatabase("first", 10) { store ->
                    StoredRuleRuntime(store, lease as RealmCatalogLease, published = { _, _ -> published }).use { runtime ->
                        runtime.install("first")
                        val town = Town(published, named, store, runtime)
                        town.drain()
                        town.body()
                    }
                }
            }
        }
    }
}

private class Town(
    private val published: ExecutionValues,
    private val named: Map<String, ResourceId>,
    private val store: StoredRepository,
    private val runtime: StoredRuleRuntime,
) {
    private val codec = StoredCodec(published.catalog, published.bindings)
    private val guard = codec.encode(GUARD).ownerKey()
    private val owners = listOf(guard, codec.encode(LOBBY.engine).ownerKey())
    private var writes = 0L

    init {
        owners.forEach(store::admit)
    }

    private fun within(use: String?) = InstancePath(listOfNotNull(use?.let { named.getValue(it).value }))

    /** Makes the changes of the event [name] in the gate [use], and lets everything that follows from them run. */
    suspend fun act(
        name: String,
        use: String? = null,
    ) {
        val at = ValueLocation(resource = named.getValue(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(GUARD)
        submit(codec.encode(published.read(at, mapOf(event), within(use)) as Changes))
    }

    /** Kotlin code takes [price] from what [purse] keeps in the gate [use], and counts it in [goods] there. */
    suspend fun buy(
        purse: String,
        goods: String,
        price: Int,
        use: String,
    ) = submit(codec.encode(BuyFixture(variable(purse, use), variable(goods, use), price)))

    /** Has a server tell that the variable [name] of the gate [use] reads as [value] because of [overrides], each of a gate. */
    suspend fun tell(
        name: String,
        use: String?,
        value: Int,
        overrides: List<Pair<String, String?>>,
    ) {
        val row = checkNotNull(toldOf(variableValue(variable(name, use), Unit).place))
        val read =
            ToldValue(
                DataValue.serializer.toJsonCode(DataValue.IntegerWrapper("$value")),
                overrides.map { (key, gate) ->
                    OverrideInForce(named.getValue(key).toResourceId(), within(gate))
                },
            )
        submit(codec.encode(TellOverrides(LOBBY, listOf(ToldOverrides(row, listOf(LOBBY), mapOf("" to read))))))
    }

    private fun variable(
        name: String,
        use: String?,
    ) = ResourceIdentity<Variable<Unit, Int>>(named.getValue(name).toResourceId(), within(use))

    private suspend fun submit(write: DataValue) {
        val seen = store.follow("engine", emptyList(), emptySet()).sequence
        val view = store.view("first", owners.associateWith { checkNotNull(store.lifetime(it)) }, seen = seen)
        view.execute(codec, write, WriteRun("write:${++writes}", java.time.Instant.EPOCH), published)
        store.commit(StoredSubmission("engine", writes), view.result()) shouldBe StoredCommit.Decided(Committed)
        drain()
    }

    suspend fun drain() {
        withTimeout(10_000) { while (runtime.step()) Unit }
        store.refusals(10).map { it.reason } shouldBe emptyList()
    }

    /** What the variable [name] of the gate [use] holds, or null while nothing is stored. */
    fun held(
        name: String,
        use: String? = null,
    ): Any? {
        val place = variableValue(variable(name, use), Unit).place
        val row = store.get(codec.wire(place).address()) ?: return null
        return published.decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
    }
}

/** What is stored for the uses of a reusable book, and the events that follow it. */
val ReusedBookEventsTest by testSuite {
    test("a change in one use starts the events of that use alone, from the value it filled in") {
        town {
            act("open", "north")
            listOf(held("opened", "north"), held("rung", "north")) shouldBe listOf(11, 11)
            listOf(held("opened", "south"), held("rung", "south"), held("opened"), held("rung")) shouldBe List(4) { null }

            act("open", "south")
            listOf(held("opened", "south"), held("rung", "south")) shouldBe listOf(2, 2)
            held("rung", "north") shouldBe 11
        }
    }

    test("an event outside the book reacts to any use, knows which one it was, and can count them all") {
        town {
            act("open", "south")
            listOf(held("busy"), held("last"), held("northern")) shouldBe listOf(2, 2, 10)

            act("open", "north")
            listOf(held("busy"), held("last"), held("northern")) shouldBe listOf(2, 11, 11)
        }
    }

    test("an override that a server tells of one use starts the events of that use, and those outside the book") {
        town {
            tell("opened", "south", 5, listOf("toll" to "south"))

            listOf(held("rung", "south"), held("rung", "north"), held("rung")) shouldBe listOf(5, null, null)
            // Changes read what is saved, which is the default of the south gate here.
            listOf(held("last"), held("opened", "south")) shouldBe listOf(1, null)
        }
    }

    test("an event that waits for an override of its book starts in the use where that one begins, and in no other") {
        town {
            tell("coins", null, 5, listOf("toll" to "north"))
            listOf(held("tolled", "north"), held("tolled", "south")) shouldBe listOf(1, null)

            tell("coins", null, 6, listOf("toll" to "north", "toll" to "south"))
            listOf(held("tolled", "north"), held("tolled", "south")) shouldBe listOf(1, 1)
        }
    }

    test("an event of a use runs for a player only while the book around that use applies to them") {
        town {
            act("visit", "north")
            act("visit", "fallen")

            listOf(held("greeted", "north"), held("greeted", "fallen")) shouldBe listOf(1, null)
        }
    }

    test("a change of a variable outside the book starts the event of every use") {
        town {
            act("earn")
            held("coins") shouldBe 1
            listOf(held("paid", "north"), held("paid", "south"), held("paid")) shouldBe listOf(1, 1, null)
        }
    }

    test("Kotlin code and formulas change one value in the use that took the place of what the book was made from") {
        town(first = "north") {
            act("open", "north")
            // Nothing names the use where that one keeps its value, as nothing did before there was a book.
            held("opened") shouldBe 11

            buy("opened", "paid", price = 1, use = "north")
            listOf(held("opened"), held("paid")) shouldBe listOf(10, 1)
        }
    }
}
