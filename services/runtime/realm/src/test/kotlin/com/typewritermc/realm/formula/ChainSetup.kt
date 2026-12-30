package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.Link
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.refused
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.pages.SequenceEntry
import com.typewritermc.engine.pages.UseBook
import com.typewritermc.engine.pages.book
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.useBook
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.values
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.InteractionContext
import com.typewritermc.extensions.basic.entries.sequence.actions.ContinueForEachMemberEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.SimpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.changes
import com.typewritermc.extensions.basic.entries.sequence.actions.condition
import com.typewritermc.extensions.basic.entries.sequence.actions.continueForEachMemberEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.inputs
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.refused
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleActionEntry
import com.typewritermc.extensions.basic.entries.sequence.actions.triggers
import com.typewritermc.extensions.basic.entries.sequence.actions.who
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.ParameterDefinition
import com.typewritermc.formula.Var
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.Book
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.setFormula
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.SetupUse
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.testkit.setup.useOf
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.Type
import com.typewritermc.types.namedUse
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

internal val player: TypeUse = ProtagonistDefinition.id.use()

internal typealias Steps = SetupList<SequenceEntry>

/**
 * The [entries] of one sequence page, beside [variables] every player has a number of, [parties], which changes make and drop,
 * and Definitions of [lists] of players, each with its formula.
 */
internal fun chain(
    name: String,
    variables: List<String> = emptyList(),
    parties: List<String> = emptyList(),
    lists: Map<String, String> = emptyMap(),
    entries: Steps.() -> Map<String, SetupHandle<*>>,
): Setup<Map<String, ResourceId>> =
    setup(name) {
        library {
            books.book("harbour") {
                pages.staticPage("score") {
                    variables.forEach { variable ->
                        elements.variable<Protagonist, Int>(variable, ProtagonistDefinition.id.use(), intUse) {
                            keys(perPlayer)
                            this.name(variable)
                            holds(oneValue(intUse, Var.Value(0)))
                        }
                    }
                    parties.forEach { party ->
                        elements.variable<Any, Any>(party, ScalarKind.UNIT.use, ScalarKind.UNIT.use) {
                            keys(keyed("id" to IdDefinition.id.use()))
                            this.name(party)
                            holds(fields(SetupField("bank", intUse, Var.Value(0))))
                        }
                    }
                    lists.forEach { (list, source) ->
                        elements.definition<Any?>(list, listType(player)) {
                            this.name(list)
                            value(input = Var.Computed(Formula(source)))
                        }
                    }
                }
                pages.sequencePage("crossing") { elements.entries().mapValues { (_, handle) -> handle.id.toSkir() } }
            }
        }
    }

internal fun reading(source: String): Var<Boolean, InteractionContext> = Var.Computed(Formula(source))

internal fun Steps.step(
    key: String,
    inputs: Map<String, TypeUse> = emptyMap(),
    next: List<Link> = emptyList(),
    condition: Var<Boolean, InteractionContext> = Var.Value(true),
    changes: String? = null,
    otherwise: List<Link> = emptyList(),
): SetupHandle<SimpleActionEntry> =
    simpleActionEntry(key) {
        name(key)
        inputs(inputs.map { (name, type) -> Parameter(name, Type(type)) })
        triggers(next)
        condition(condition)
        changes?.let { changes(Var.Computed(Formula(it))) }
        refused(otherwise)
    }

/** A use of [book] with what it is [given]. It can stand on this page though its type is none of those the page names. */
internal fun SetupList<Nothing>.use(
    key: String,
    book: SetupHandle<Book>,
    given: SetupUse = useOf(),
): SetupHandle<UseBook<Any>> {
    @Suppress("UNCHECKED_CAST")
    val elements = this as SetupList<UseBook<Any>>
    return elements.useBook<Any>(key, TypeUse.UNKNOWN) {
        name(key)
        this.book = book
        values(given)
    }
}

/** An entry that goes on through [next] for each player of [who]. */
internal fun Steps.forEach(
    key: String,
    who: String,
    inputs: Map<String, TypeUse> = emptyMap(),
    next: List<Link> = emptyList(),
    changes: String? = null,
): SetupHandle<ContinueForEachMemberEntry> =
    continueForEachMemberEntry(key) {
        name(key)
        inputs(inputs.map { (name, type) -> Parameter(name, Type(type)) })
        who(Var.Computed(Formula(who)))
        triggers(next)
        changes?.let { changes(Var.Computed(Formula(it))) }
    }

internal fun Steps.happening(
    key: String,
    next: List<Link> = emptyList(),
    otherwise: List<Link> = emptyList(),
): SetupHandle<EventEntry<FixtureHappening>> =
    eventEntry<FixtureHappening>(key, FixtureHappeningDefinition.id.use()) {
        name(key)
        triggers(next)
        refused(otherwise)
    }

internal val INPUTS = ValuePath.root.field("inputs")

/** Has [entry] ask for exactly [inputs]. */
internal fun RealmFixture.ask(
    entry: ResourceId,
    vararg inputs: Pair<String, TypeUse>,
): EditIntent {
    val list = StandardTypes.list.namedUse(listOf(ParameterDefinition.id.use())).use
    return EditIntent.createSetValue(
        at = ValueLocation.of(entry, INPUTS),
        value = encoder.encode(list, inputs.map { (name, type) -> Parameter(name, Type(type)) }),
    )
}

/** What a creator reads about each entry of a chain that has a problem, by its name. */
internal suspend fun RealmFixture.problems(entries: Map<String, ResourceId>): Map<String, List<Pair<String, String>>> {
    settle()
    return entries.mapValues { (_, id) -> errorsOn(id).map { it.code to it.message } }.filterValues { it.isNotEmpty() }
}

/** Has the changes of [entry] say [source]. */
internal suspend fun RealmFixture.change(
    entry: ResourceId,
    source: String,
) = commit(setFormula(ValueLocation.of(entry, ValuePath.root.field("changes").field("formula")), source)).shouldBeCommitted()

/** The catalog of a deployment whose chains have an action for a step. */
internal val chainCatalog =
    RealmCatalog(artifacts = routeFixtureCatalog.artifacts + RealmCatalog.extension("typewritermc:basic", SimpleActionEntry::class))
