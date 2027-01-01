package com.typewritermc.realm.formula

import com.typewritermc.authoring.descendants
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.audiences.children
import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.runsWhen
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.field
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.PriorityDefinition
import com.typewritermc.events.PriorityFields
import com.typewritermc.events.RunsWhen
import com.typewritermc.events.VariableSubscriberFields
import com.typewritermc.formula.FilledInputDefinition
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaDefinition
import com.typewritermc.formula.InputValue
import com.typewritermc.formula.InputValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.formula.VarDefinition
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.identity.IdDefinition
import com.typewritermc.library.BookFields
import com.typewritermc.library.BookImport
import com.typewritermc.library.Imports
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.imports
import com.typewritermc.library.library
import com.typewritermc.library.title
import com.typewritermc.realm.authoring.readNow
import com.typewritermc.realm.collection.readLinkTargets
import com.typewritermc.realm.operation.ResourceOperationRuntime
import com.typewritermc.realm.operation.WorkingObservation
import com.typewritermc.realm.operation.overrideInspector
import com.typewritermc.realm.routes.drops
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.linkValue
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.typesOf
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.Setup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureBeltDefinition
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testing.routes.FixtureMistDefinition
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.Ref
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.actualType
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.listValue
import com.typewritermc.types.member
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContain
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.collection.LinkTargetCollection
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.resource_operations.ConfigurationChange
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** An override of [variable], under the audience `guests` when it is [inside]. */
private class Overriding(
    val variable: String,
    val value: String = "value",
    val during: String = "true",
    val field: String = "",
    val inside: Boolean = false,
)

/** An event that follows [variable] and [runs] for some of its changes, or when the override [begins] begins. */
private class Follower(
    val variable: String,
    val runs: RunsWhen = RunsWhen.ReadsDifferently,
    val begins: String? = null,
)

/** What a creator reads about an override while writing it. */
val OverrideFindingsTest by testSuite {
    test("an override of a value, of one field of a thing and of who is in an audience has nothing wrong with it") {
        problemsOf(
            "override-fine",
            "open" to Overriding("gate", "true", during = "raid"),
            "double" to Overriding("Faction", "value * 2", field = "field-war_points"),
            "tired" to Overriding("stamina", "value - 1", during = "gate", inside = true),
        ) shouldBe emptyMap()
    }

    test("in an override of a thing with an Id, the name of its key is that thing itself") {
        problemsOf(
            "override-thing",
            "feared" to Overriding("Party", "value + party.kills", during = "party.kills >= 10", field = "field-bank"),
            "itself" to Overriding("Party", "value + 1", during = "party.bank > 0", field = "field-bank"),
        ) shouldBe
            mapOf(
                "itself" to
                    listOf("live_reads_itself" to "This leads back to `Party`, which this override changes, so it has no answer."),
            )
    }

    test("a variable of an imported book can be changed, and a circle through it is refused") {
        problemsOf("override-imported", "cheap" to Overriding("price", "0", during = "raid")) shouldBe emptyMap()
        problemsOf("override-imported-circle", "cheap" to Overriding("price", "price - 1")) shouldBe
            mapOf(
                "cheap" to
                    listOf("live_reads_itself" to "This leads back to `price`, which this override changes, so it has no answer."),
            )
    }

    test("an override can be dropped on an audience, though its own lines hold any value") {
        withSetup(siege("override-under-audience", "open" to Overriding("gate", "true")), catalog = chainCatalog) { named ->
            val link = drops(named.getValue("open")).getValue("LinkWith")
            link.destinations shouldContain named.getValue("guests")
        }
    }

    test("a thing needs one of the fields it has") {
        val content =
            siege(
                "override-field",
                "double" to Overriding("Faction", "1", field = "field-war_points"),
                "open" to Overriding("gate", "true"),
            )
        withSetup(content, catalog = chainCatalog) { named ->
            suspend fun choosing(
                override: String,
                field: String,
            ): List<String> {
                val at = ValueLocation.of(named.getValue(override), ValuePath.root.field("field"))
                commit(EditIntent.createSetValue(at = at, value = DataValue.StringValueWrapper(field))).shouldBeCommitted()
                return problemsOn(named.getValue(override)).filter { it.first == "override_field" }.map { it.second }
            }

            choosing("double", "") shouldBe listOf("Choose which field of `Faction` this changes.")
            choosing("double", "field-allies") shouldBe listOf("`Faction` no longer has the field this changes.")
            choosing("double", "field-bank") shouldBe emptyList()
            problemsOn(named.getValue("double")) shouldBe emptyList()
            choosing("open", "field-war_points") shouldBe listOf("`gate` no longer has the field this changes.")
        }
    }

    test("a line is about a key the variable has, with a value that fits it") {
        withSetup(
            siege("override-lines", "double" to Overriding("Faction", "1", field = "field-war_points")),
            catalog = chainCatalog,
        ) { named ->
            val double = named.getValue("double")
            val name = keyOf(named.getValue("Faction"), 0)

            fill(double, name to (textUse to "\"red\""))
            problemsOn(double) shouldBe emptyList()

            fill(double, name to (intUse to "3"))
            problemsOn(double) shouldBe listOf("override_key" to "`name` is String, not Int.")

            fill(double, "gone" to (textUse to "\"red\""))
            problemsOn(double) shouldBe emptyList()
            readNow(ContentFindings(double)).map { it.code to it.severity } shouldBe
                listOf("override_key" to DiagnosticSeverity.WARNING)
        }
    }

    test("only under an audience somebody is inside, and there it has to be clear which key that is") {
        val content =
            siege(
                "override-inside",
                "outside" to Overriding("stamina"),
                "shared" to Overriding("gate", inside = true),
                "owed" to Overriding("debt", inside = true),
            )
        withSetup(content, catalog = chainCatalog) { named ->
            val (outside, shared, owed) = listOf("outside", "shared", "owed").map(named::getValue)
            problemsOn(shared) shouldBe
                listOf(
                    "override_inside" to
                        "Under an audience, an override can only change a variable with a player among its keys. `gate` has none.",
                )
            problemsOn(owed) shouldBe
                listOf(
                    "override_inside" to
                        "Say whether `from` or `to` is the player inside the audience: fill in `protagonist` for that key.",
                )

            fill(owed, keyOf(named.getValue("debt"), 1) to (player to "protagonist"))
            problemsOn(owed) shouldBe emptyList()

            fill(outside, keyOf(named.getValue("stamina"), 0) to (player to "protagonist"))
            problemsOn(outside).map { it.first } shouldBe listOf("override_inside")
        }
    }

    test("only what fits is offered: variables of this book and imported ones, and under an audience those with a player as a key") {
        val content = siege("override-offered", "outside" to Overriding("gate"), "inside" to Overriding("stamina", inside = true))
        withSetup(content, catalog = chainCatalog) { named ->
            fun offered(link: ValueLocation) =
                views.capture().use { lease ->
                    val found = lease.root.readLinkTargets(LinkTargetCollection(link = link, collection = null), "", 0, 50).targets
                    named.filterValues { it in found }.keys
                }

            fun variablesFor(override: String) = offered(ValueLocation.of(named.getValue(override), ValuePath.root.field("variable")))
            variablesFor("outside") shouldBe setOf("gate", "raid", "east", "west", "stamina", "debt", "Faction", "Party", "price")
            variablesFor("inside") shouldBe setOf("stamina", "debt")

            val another = ValuePath.root.field("children").item(ItemId(value = "another"))
            offered(ValueLocation.of(named.getValue("guests"), another)) shouldBe setOf("inside")
        }
    }

    test("what the game gives is offered in every book, can be overridden and read, and cannot be written") {
        val content = siege("override-game", "tired" to Overriding("stamina", "value + 1"))
        withSetup(content, catalog = chainCatalog) { named ->
            val tired = named.getValue("tired")
            val mist = resources.typesOf(FixtureMistDefinition.id).single()
            val at = ValueLocation.of(tired, ValuePath.root.field("variable"))
            views.capture().use { lease ->
                lease.root.readLinkTargets(LinkTargetCollection(link = at, collection = null), "", 0, 50).targets shouldContain mist
            }

            val chosen = record(tired).valueAt(at.path) as DataValue.NamedWrapper
            val endpoint = (chosen.payload as DataValue.LinkWrapper).value.endpoint

            suspend fun choose(thing: ResourceId) =
                commit(EditIntent.createSetValue(at = at, value = linkValue(chosen.actualType, endpoint, thing))).shouldBeCommitted()
            choose(resources.typesOf(FixtureBeltDefinition.id).single())
            problemsOn(tired) shouldBe emptyList()
            readNow(ContentFindings(tired)).map { it.code to it.message } shouldBe
                listOf("override_unheard" to "This is about every `place`, so no player sees it. Choose which one in For.")
            choose(mist)
            readNow(ContentFindings(tired)) shouldBe emptyList()

            val changes = readNow(FormulasOf(named.getValue("act"))).single { it.changes }

            fun problems(source: String) =
                views
                    .capture()
                    .use { lease -> lease.root.read { reads -> with(reads) { changes.at.explained(source, null) } } }
                    ?.problems
                    ?.map { it.message }
            problems("stamina(protagonist) = mist(protagonist)") shouldBe problems("stamina(protagonist) = stamina(protagonist)")
            problems("mist(protagonist) = 3").orEmpty() shouldContain
                "The game decides what `mist(protagonist)` is, so nothing can write it. An override can change it for a while."
        }
    }

    test("a formula that leads back to what its override changes is refused, and one that reads anything else is not") {
        fun circle(name: String) =
            listOf("live_reads_itself" to "This leads back to `$name`, which this override changes, so it has no answer.")
        problemsOf(
            "override-circle",
            "during itself" to Overriding("gate", "true", during = "!gate"),
            "value itself" to Overriding("stamina", "stamina + 1"),
            "through a definition" to Overriding("raid", "true", during = "weary"),
            "first way" to Overriding("east", "true", during = "west"),
            "way back" to Overriding("west", "true", during = "east"),
            "only reads" to Overriding("Faction", "if (gate) 0 else value", field = "field-war_points"),
        ) shouldBe
            mapOf(
                "during itself" to circle("gate"),
                "value itself" to circle("stamina"),
                "through a definition" to circle("raid"),
                "first way" to circle("east"),
                "way back" to circle("west"),
            )
    }

    test("the condition of the book cannot need what an override for a player changes, and may need what one for everyone does") {
        problemsOf(
            "override-book",
            "tired" to Overriding("stamina", "0"),
            "open" to Overriding("gate", "true"),
            condition = "stamina > 5 && gate",
        ) shouldBe
            mapOf(
                "tired" to
                    listOf(
                        "override_circle" to
                            "The condition of this book needs `stamina`, which this override only changes while that holds.",
                    ),
            )
    }

    test("two overrides of the same value with the same priority get a warning until one of them has a higher one") {
        val content =
            siege(
                "override-priority",
                "open" to Overriding("gate", "true"),
                "shut" to Overriding("gate", "false"),
                "war" to Overriding("Faction", "1", field = "field-war_points"),
                "bank" to Overriding("Faction", "2", field = "field-bank"),
                "red" to Overriding("Faction", "3", field = "field-war_points"),
            )
        withSetup(content, catalog = chainCatalog) { named ->
            suspend fun warnings(): Map<String, List<String>> {
                settle()
                return listOf("open", "shut", "war", "bank", "red")
                    .associateWith { key ->
                        readNow(ContentFindings(named.getValue(key)))
                            .filter { it.code == "override_priority" && it.severity == DiagnosticSeverity.WARNING }
                            .map { it.message.substringBefore(',') }
                    }.filterValues { it.isNotEmpty() }
            }
            val name = keyOf(named.getValue("Faction"), 0)
            val gates = mapOf("open" to listOf("`shut` also changes `gate`"), "shut" to listOf("`open` also changes `gate`"))
            val factions = mapOf("war" to listOf("`red` also changes `Faction`"), "red" to listOf("`war` also changes `Faction`"))

            fill(named.getValue("red"), name to (textUse to "\"red\""))
            warnings() shouldBe gates + factions

            fill(named.getValue("war"), name to (textUse to "\"blue\""))
            warnings() shouldBe gates

            operate(listOf(named.getValue("open"))) {
                configure(
                    PriorityDefinition.appliedRecord,
                    PriorityFields.priority.path,
                    ConfigurationChange.SetWrapper(DataValue.IntegerWrapper("5")),
                )
            }.shouldBeCommitted()
            warnings() shouldBe emptyMap()
        }
    }

    test("an event can only choose an override of the variable it follows, and only those are offered") {
        val overrides =
            arrayOf(
                "open" to Overriding("gate", "true"),
                "shut" to Overriding("gate", "false"),
                "calm" to Overriding("raid", "false"),
            )
        val content =
            siege(
                "override-chosen",
                *overrides,
                followers = mapOf("opened" to Follower("gate", begins = "open"), "wrong" to Follower("gate", begins = "calm")),
            )
        withSetup(content, catalog = chainCatalog) { named ->
            problemsOn(named.getValue("opened")) shouldBe emptyList()
            problemsOn(named.getValue("wrong")) shouldBe
                listOf("variable_event_override" to "`calm` does not change `gate`, so it never starts this event.")
            commit(rename(named.getValue("calm"), "")).shouldBeCommitted()
            problemsOn(named.getValue("wrong")) shouldBe
                listOf("variable_event_override" to "`Override` does not change `gate`, so it never starts this event.")

            val chosen = VariableSubscriberFields.runsWhen.path.field("override")
            views.capture().use { lease ->
                val link = LinkTargetCollection(link = ValueLocation.of(named.getValue("opened"), chosen), collection = null)
                val found = lease.root.readLinkTargets(link, "", 0, 50).targets
                named.filterValues { it in found }.keys shouldBe setOf("open", "shut")
            }
        }
    }

    test("an override of every thing gets a warning when an event waits for it, until For says which one") {
        val war = "war" to Overriding("Faction", "1", field = "field-war_points")
        val followers = mapOf("differs" to Follower("Faction"), "saved" to Follower("Faction", RunsWhen.Saved))
        withSetup(siege("override-unheard", war, followers = followers), catalog = chainCatalog) { named ->
            val override = named.getValue("war")

            suspend fun warnings(): List<String> {
                settle()
                return readNow(ContentFindings(override)).filter { it.code == "override_unheard" }.map { it.message }
            }

            warnings() shouldBe listOf("This is about every `name`, so `differs` cannot start because of it. Choose which one in For.")
            fill(override, keyOf(named.getValue("Faction"), 0) to (textUse to "\"red\""))
            warnings() shouldBe emptyList()
        }
    }

    test("the inspector of a variable shows why it reads as it does: its overrides by priority, and what is saved below them") {
        val content =
            siege(
                "override-layers",
                "open" to Overriding("gate", "true", during = "raid"),
                "shut" to Overriding("gate", "false"),
                "double" to Overriding("Faction", "value * 2", field = "field-war_points"),
            )
        withSetup(content, catalog = chainCatalog) { named ->
            operate(listOf(named.getValue("shut"))) {
                configure(
                    PriorityDefinition.appliedRecord,
                    PriorityFields.priority.path,
                    ConfigurationChange.SetWrapper(DataValue.IntegerWrapper("5")),
                )
            }.shouldBeCommitted()
            settle()

            /** The layers of each value of [variable]: whose they are, and what they wait for. */
            fun layers(variable: String): Map<String, List<Pair<String, String?>>> {
                val working = WorkingObservation(views.read { it.observationId })
                val sections =
                    ResourceOperationRuntime(views, listOf(overrideInspector)).inspect(
                        named.getValue(variable),
                        views.read {
                            it.catalog.generation
                        },
                        working,
                    )
                return sections.flatMap { it.fields }.associate { field ->
                    // Every override here is in one book, and what is saved is in none that has to be said.
                    field.layers.map { layer -> layer.book?.let { record(it).valueAt(BookFields.title.path) } } shouldBe
                        List(field.layers.size - 1) { DataValue.StringValueWrapper("siege") } + null
                    val label = (field.path.segments.single() as PathSegment.FieldWrapper).value.name
                    label to
                        field.layers.map { layer ->
                            val whose = named.entries.single { it.value == layer.at?.resource }.key
                            whose to layer.during?.descendants()?.firstNotNullOf { (it.value as? DataValue.StringValueWrapper)?.value }
                        }
                }
            }
            layers("gate") shouldBe mapOf("value" to listOf("shut" to "true", "open" to "raid", "gate" to null))
            layers("Faction") shouldBe mapOf("war_points" to listOf("double" to "true", "Faction" to null))
            layers("stamina") shouldBe emptyMap()
        }
    }

    test("in changes, a name that an override changes gets a note, unless it is written there or says which value it wants") {
        val content =
            siege(
                "override-notes",
                "open" to Overriding("gate", "true"),
                "double" to Overriding("Faction", "value * 2", field = "field-war_points"),
            )
        withSetup(content, catalog = chainCatalog) { named ->
            fun others(source: String): List<String> {
                val site = readNow(FormulasOf(named.getValue("act"))).single { it.changes }
                val explained =
                    views.capture().use { lease -> lease.root.read { reads -> with(reads) { site.at.explained(source, null) } } }
                explained?.problems shouldBe emptyList()
                return explained?.notes.orEmpty().map { source.substring(it.span.start, it.span.end) + " to " + it.other }
            }

            others("raid = gate") shouldBe listOf("gate to gate.current")
            others("raid = gate.saved || gate.current") shouldBe emptyList()
            others("gate = !raid") shouldBe emptyList()
            others("Faction(\"Red\").bank += Faction(\"Red\").war_points") shouldBe
                listOf("Faction(\"Red\").war_points to Faction(\"Red\").war_points.current")
            others("Faction(\"\$gate\").war_points += 1") shouldBe listOf("gate to {gate.current}")
        }
    }
}

/** The errors a creator reads about each of [overrides] that has any. */
private suspend fun problemsOf(
    name: String,
    vararg overrides: Pair<String, Overriding>,
    condition: String? = null,
): Map<String, List<Pair<String, String>>> {
    val found = linkedMapOf<String, List<Pair<String, String>>>()
    withSetup(siege(name, *overrides), catalog = chainCatalog) { named ->
        condition?.let { appliesWhile(boundFormula(it, named), named.getValue("siege")) }
        overrides.forEach { (key) -> found[key] = problemsOn(named.getValue(key)) }
    }
    return found.filterValues { it.isNotEmpty() }
}

private suspend fun RealmFixture.problemsOn(entry: ResourceId): List<Pair<String, String>> {
    settle()
    return errorsOn(entry).map { it.code to it.message }
}

/** The id by which the lines of an override name the key at [index] of [variable]. */
private fun RealmFixture.keyOf(
    variable: ResourceId,
    index: Int,
): String {
    val keys = record(variable).valueAt(KEYS)?.unwrapNamed() as DataValue.ListValueWrapper
    return keys.value.items[index]
        .id.value
}

/** Has the book [siege] count only while [condition] is true. */
private suspend fun RealmFixture.appliesWhile(
    condition: Formula,
    siege: ResourceId,
) {
    val at = BookFields.condition.path
    // Its default is a plain value, which takes the same type arguments as a formula.
    val plain = (record(siege).valueAt(at) as DataValue.NamedWrapper).actualType
    val type = VarDefinition.id.member("Computed").namedUse(plain.arguments)
    val value = DataValue.named(type, DataValue.record("formula" to encoder.encode(FormulaDefinition.id.use(), condition)))
    commit(EditIntent.createSetValue(at = at.on(siege), value = value)).shouldBeCommitted()
}

/** Has [override] say who each of [lines] is, by the id of its key. */
private suspend fun RealmFixture.fill(
    override: ResourceId,
    vararg lines: Pair<String, Pair<TypeUse, String>>,
) {
    val items =
        lines.map { (key, line) ->
            val (type, source) = line
            val filled = encoder.encode(InputValueDefinition.id.use(listOf(type)), InputValue<Any?>(key, Var.Computed(Formula(source))))
            ListItem(id = ItemId(value = "line-$key"), value = filled)
        }
    val list = StandardTypes.list.namedUse(listOf(FilledInputDefinition.id.use()))
    val value = DataValue.named(list, DataValue.listValue(items))
    commit(EditIntent.createSetValue(at = ValueLocation.of(override, KEYS), value = value)).shouldBeCommitted()
}

private val KEYS = ValuePath.root.field("keys")

/** A book `siege` with a variable of every kind, [overrides] and [followers], beside the book `market` it imports, with `price`. */
private fun siege(
    name: String,
    vararg overrides: Pair<String, Overriding>,
    followers: Map<String, Follower> = emptyMap(),
): Setup<Map<String, ResourceId>> =
    setup(name) {
        library {
            val price =
                books.book("market") {
                    pages.staticPage("prices") {
                        elements.variable<Any, Int>("price", ScalarKind.UNIT.use, intUse) {
                            this.name("price")
                            holds(oneValue(intUse, Var.Value(1)))
                        }
                    }
                }
            val market = books.idOf("market")
            books.book("siege") {
                title("siege")
                imports(Imports(books = listOf(BookImport(Ref(market)))))
                val siege = handle.id.toSkir()
                val variables =
                    pages.staticPage("state") {
                        val switches =
                            listOf("gate", "raid", "east", "west").associateWith { name ->
                                elements.variable<Any, Any>(name, ScalarKind.UNIT.use, booleanUse) {
                                    this.name(name)
                                    holds(oneValue(booleanUse, Var.Value(false)))
                                }
                            }
                        val stamina =
                            elements.variable<Any, Any>("stamina", player, intUse) {
                                keys(perPlayer)
                                this.name("stamina")
                                holds(oneValue(intUse, Var.Value(10)))
                            }
                        val debt =
                            elements.variable<Any, Any>("debt", ScalarKind.UNIT.use, intUse) {
                                keys(keyed("from" to player, "to" to player))
                                this.name("debt")
                                holds(oneValue(intUse, Var.Value(0)))
                            }
                        val faction =
                            elements.variable<Any, Any>("Faction", ScalarKind.UNIT.use, ScalarKind.UNIT.use) {
                                keys(keyed("name" to textUse))
                                this.name("Faction")
                                holds(fields(SetupField("war_points", intUse, Var.Value(0)), SetupField("bank", intUse, Var.Value(0))))
                            }
                        val party =
                            elements.variable<Any, Any>("Party", ScalarKind.UNIT.use, ScalarKind.UNIT.use) {
                                keys(keyed("party" to IdDefinition.id.use()))
                                this.name("Party")
                                holds(fields(SetupField("kills", intUse, Var.Value(0)), SetupField("bank", intUse, Var.Value(0))))
                            }
                        elements.definition<Any?>("weary", booleanUse) {
                            this.name("weary")
                            value(input = computed("!raid"))
                        }
                        switches + mapOf("stamina" to stamina, "debt" to debt, "Faction" to faction, "Party" to party, "price" to price)
                    }
                val act =
                    pages.sequencePage("acts") {
                        elements.eventEntry<FixtureHappening>("act", FixtureHappeningDefinition.id.use()) {
                            this.name("act")
                            changes(Var.Computed(Formula("raid = true")))
                        }
                    }
                pages
                    .manifestPage("overrides") {
                        val entries =
                            overrides.associate { (key, overriding) ->
                                val type = if (overriding.variable in listOf("gate", "raid", "east", "west")) booleanUse else intUse
                                key to
                                    elements.overrideEntry<Any?>(key, type) {
                                        this.name(key)
                                        variable = variables.getValue(overriding.variable)
                                        field(overriding.field)
                                        during(Var.Computed(Formula(overriding.during)))
                                        result(Var.Computed(Formula(overriding.value)))
                                    }
                            }
                        val guests =
                            elements.formulaAudienceEntry("guests") {
                                this.name("guests")
                                children = overrides.filter { (_, it) -> it.inside }.map { (key) -> entries.getValue(key) }.toSet()
                                criterion(Var.Value(true))
                            }
                        val named =
                            (variables + entries + mapOf("guests" to guests)).mapValues { (_, handle) -> handle.id.toSkir() } +
                                mapOf("act" to act.id.toSkir(), "siege" to siege)
                        entries to named
                    }.let { (entries, named) ->
                        val events =
                            pages.sequencePage("followers") {
                                followers.mapValues { (key, follower) ->
                                    val followed = variables.getValue(follower.variable)
                                    elements
                                        .variableEventEntry<Any, Any>(
                                            key,
                                            ScalarKind.UNIT.use,
                                            TypeDefinitionId.derived(followed.id.toSkir(), "T").use(),
                                        ) {
                                            this.name(key)
                                            variable = followed
                                            runsWhen(
                                                follower.begins?.let { RunsWhen.OverrideBegins(Ref(entries.getValue(it).id)) }
                                                    ?: follower.runs,
                                            )
                                        }.id
                                        .toSkir()
                                }
                            }
                        named + events
                    }
            }
        }
    }
