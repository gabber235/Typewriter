package com.typewritermc.realm.storage

import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.value
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.formula.Formula
import com.typewritermc.formula.FormulaDefinition
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.formula.on
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.ContentTypes
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.rename
import com.typewritermc.realm.testing.setTypes
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.RequirementDefinition
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testing.routes.fixtureStaticEntry
import com.typewritermc.testing.routes.name
import com.typewritermc.testkit.setup.SetupHolds
import com.typewritermc.testkit.setup.encode
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.listValue
import com.typewritermc.types.named
import com.typewritermc.types.namedUse
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Instant

internal val ALICE = Protagonist(PrincipalId("minecraft", "alice"))
internal val BOB = Protagonist(PrincipalId("minecraft", "bob"))
internal val player = ProtagonistDefinition.id.use()

/** A published page of whole number variables, each with its keys, and of changes to them, each called by its name. */
internal class Kept(
    private val realm: RealmFixture,
    private val named: Map<String, ResourceId>,
    private val store: StoredRepository,
) {
    private var runs = 0L
    private var writes = 0L
    var published: ExecutionValues? = null

    fun named(name: String) = named.getValue(name)

    suspend fun publish() {
        published = realm.publishToEngine().execution
    }

    /** Runs the changes [name] for [who], and [beforeCommit] once they ran for the first time. */
    suspend fun act(
        name: String,
        who: Protagonist = ALICE,
        beforeCommit: suspend () -> Unit = {},
    ): Decision {
        val values = checkNotNull(published)
        val at = ValueLocation(resource = named(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(who)
        val codec = StoredCodec(values.catalog, values.bindings)
        val owner = codec.encode(who).ownerKey()
        store.admit(owner)
        val changes = codec.encode(values.read(at, mapOf(event)) as Changes)
        val run = WriteRun("write:${++runs}", Instant.EPOCH)

        fun evaluated(): StoredEvaluation {
            val seen = store.follow("engine", emptyList(), emptySet()).sequence
            val view = store.view("first", mapOf(owner to checkNotNull(store.lifetime(owner))), seen = seen)
            view.execute(codec, changes, run, values)
            return view.result()
        }

        var result = evaluated()
        beforeCommit()
        while (true) {
            when (val commit = store.commit(StoredSubmission("engine", writes + 1), result)) {
                is StoredCommit.Decided -> return commit.decision.also { writes++ }
                StoredCommit.Retry -> result = evaluated()
                StoredCommit.OutOfOrder -> error("The changes $name were handed in out of order")
            }
        }
    }

    /** Resets [who], which ends every row that is theirs. */
    fun reset(who: Protagonist) = purge(who, forget = false)

    /** Deletes [who], after which nothing points to them any more either. */
    fun delete(who: Protagonist) = purge(who, forget = true)

    private fun purge(
        who: Protagonist,
        forget: Boolean,
    ) {
        val values = checkNotNull(published)
        store.purge(StoredCodec(values.catalog, values.bindings).encode(who).ownerKey(), forget) shouldBe true
    }

    /** Runs what waits, as the realm does between two changes. */
    suspend fun drain() {
        val values = checkNotNull(published)
        val active = routeFixtureCatalog.activate("kept")
        active.owner.use {
            active.lease.use { lease ->
                StoredRuleRuntime(store, lease as RealmCatalogLease, published = { _, _ -> values }).use { runtime ->
                    withTimeout(10_000) { while (runtime.step()) Unit }
                }
            }
        }
    }

    /** How many rows are stored of the variable [name], also those that read as empty by now. */
    fun rows(name: String): Long = store.count(checkNotNull(published).declarationOf(named(name)))

    /**
     * The edits after which the variable [name] holds [holds] instead. A setup writes down which type its empty list of
     * requirements stood for, where a creator's keeps following what the variable holds, as it does after this.
     */
    fun holding(
        name: String,
        holds: SetupHolds,
    ): Array<EditIntent> {
        val judged = RequirementDefinition.id.use(listOf(TypeDefinitionId.derived(named(name), "T").use()))
        val none = DataValue.named(StandardTypes.list.namedUse(listOf(judged)), DataValue.listValue(emptyList()))
        return arrayOf(
            EditIntent.createSetValue(at = VariableFields.holds.path.on(named(name)), value = realm.encoder.encode(holds)),
            EditIntent.createSetValue(at = VariableFields.requirements.path.on(named(name)), value = none),
        )
    }

    /** The edit after which the changes [act] are [source]. */
    fun changing(
        act: String,
        source: String,
    ) = EditIntent.createSetValue(
        at =
            EventEntryFields.changes.path
                .field("formula")
                .on(named(act)),
        value = realm.encoder.encode(FormulaDefinition.id.use(), boundFormula(source, named)),
    )

    /** What the variable [name] keeps for [key], or null when nothing is stored for it. */
    fun held(
        name: String,
        key: Any = Unit,
    ): Any? {
        val values = checkNotNull(published)
        val declaration = place(name, key).declaration as Declaration.Content
        return row(name, key)?.let { values.decode(declaration, DataValue.serializer.fromJson(it)) }
    }

    /** What is stored of the variable [name] for [key], as it is, or null without a row. */
    fun row(
        name: String,
        key: Any,
    ): JsonElement? {
        val values = checkNotNull(published)
        return store.get(StoredCodec(values.catalog, values.bindings).wire(place(name, key)).address())
    }

    private fun place(
        name: String,
        key: Any,
    ) = variableValue(ResourceIdentity<Variable<Any, Int>>(named(name).toResourceId()), key).place
}

/** The edit that gives [variable] the [rules], by what they ask, with what they say. */
private fun RealmFixture.ruling(
    named: Map<String, ResourceId>,
    variable: String,
    rules: Map<String, String>,
): EditIntent {
    val judged = RequirementDefinition.id.use(listOf(TypeDefinitionId.derived(named.getValue(variable), "T").use()))
    val requirements = rules.map { (asked, said) -> Requirement<Any>(Var.Computed(boundFormula(asked, named)), Var.Value(said)) }
    return EditIntent.createSetValue(
        at = VariableFields.requirements.path.on(named.getValue(variable)),
        value = encoder.encode(StandardTypes.list.use(listOf(judged)), requirements),
    )
}

/** One variable of the page, for each set of [keys]. The [rules] on it are its requirements by what they ask, with what they say. */
internal class KeptVariable(
    val keys: List<Parameter> = emptyList(),
    val holds: SetupHolds = oneValue(intUse, Var.Value(0)),
    val requirements: List<Requirement<Any>> = emptyList(),
    val rules: Map<String, String> = emptyMap(),
)

/** An event that runs the changes [act] for each change of [variable], which holds a [type] for each player, that [condition] is true for. */
internal class Followed(
    val variable: String,
    val type: TypeUse,
    val condition: String,
    val act: String,
)

/** A Definition of the function [type] that gives what [source] says. */
internal class KeptFunction(
    val type: TypeUse,
    val source: String,
)

/** Variables that each hold a whole number for their keys. */
internal fun numbers(variables: Map<String, List<Parameter>>): ((String) -> ResourceId) -> Map<String, KeptVariable> =
    { variables.mapValues { (_, keys) -> KeptVariable(keys) } }

/**
 * Runs [body] on a realm that published [variables], which can name each other, the type "mood" of [moods] and the [entries]
 * by id, the [functions], the changes [acts], and the events [follows]. A change that ends something empties at most
 * [emptiedAtOnce] rows itself.
 */
internal suspend fun keeping(
    name: String,
    variables: ((String) -> ResourceId) -> Map<String, KeptVariable>,
    acts: Map<String, String>,
    moods: ContentTypes? = null,
    entries: List<String> = emptyList(),
    follows: ((String) -> ResourceId) -> Map<String, Followed> = { emptyMap() },
    functions: ((String) -> ResourceId) -> Map<String, KeptFunction> = { emptyMap() },
    emptiedAtOnce: Int = 500,
    body: suspend RealmFixture.(Kept) -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
    val ruled = linkedMapOf<String, Map<String, String>>()
    val page =
        setup(name) {
            library {
                books.book("town") {
                    pages.staticPage("ledger") {
                        for (entry in entries) named[entry] = elements.fixtureStaticEntry(entry) { this.name(entry) }.id.toSkir()
                        moods?.let {
                            val id = elements.idOf("mood").toSkir()
                            named["mood"] = id
                            val mood = it.on(id)
                            elements.definition<Any?>("mood", mood.use) {
                                this.name("mood")
                                types = mood.types
                                value(input = computed("Calm"))
                            }
                        }
                        val kept = variables { elements.idOf(it).toSkir() }
                        kept.forEach { (key, variable) -> if (variable.rules.isNotEmpty()) ruled[key] = variable.rules }
                        for ((key, variable) in kept) {
                            named[key] =
                                elements
                                    .variable<Any, Any>(key, ScalarKind.UNIT.use, ScalarKind.UNIT.use) {
                                        this.name(key)
                                        keys(variable.keys)
                                        holds(variable.holds)
                                        if (variable.requirements.isNotEmpty()) requirements(variable.requirements)
                                    }.id
                                    .toSkir()
                        }
                        for ((key, function) in functions(named::getValue)) {
                            named[key] =
                                elements
                                    .definition<Any?>(key, function.type) {
                                        this.name(key)
                                        value(Var.Value(boundFormula(function.source, named)))
                                    }.id
                                    .toSkir()
                        }
                    }
                    pages.sequencePage("acts") {
                        for ((act, source) in acts) {
                            named[act] =
                                elements
                                    .eventEntry<FixtureHappening>(act, FixtureHappeningDefinition.id.use()) {
                                        this.name(act)
                                        changes(Var.Computed(boundFormula(source, named)))
                                    }.id
                                    .toSkir()
                        }
                        for ((name, followed) in follows(named::getValue)) {
                            named[name] =
                                elements
                                    .variableEventEntry<Protagonist, Any>(name, player, followed.type) {
                                        this.name(name)
                                        variable = SetupHandle(named.getValue(followed.variable).toResourceId())
                                        condition(Var.Computed(boundFormula(followed.condition, named)))
                                        changes(Var.Computed(boundFormula(followed.act, named)))
                                    }.id
                                    .toSkir()
                        }
                    }
                }
            }
        }
    withSetup(page, catalog = routeFixtureCatalog) {
        // A rule can name what reads its own variable, so all of that is there first.
        for ((variable, rules) in ruled) commit(ruling(named, variable, rules)).shouldBeCommitted()
        settle()
        storedDatabase("first", emptiedAtOnce = emptiedAtOnce) { store -> body(Kept(this, named, store).also { it.publish() }) }
    }
}
