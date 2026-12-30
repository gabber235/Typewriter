package com.typewritermc.realm.storage

import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.deadline
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.SequenceEntry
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
import com.typewritermc.formula.DefinitionScope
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
import com.typewritermc.realm.formula.chainCatalog
import com.typewritermc.realm.formula.on
import com.typewritermc.realm.formula.step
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
import com.typewritermc.setup.SetupList
import com.typewritermc.setup.setup
import com.typewritermc.stored.Attempt
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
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
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.JsonElement
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.stored.WhenRefused
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Clock
import java.time.Instant
import java.time.ZoneOffset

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

    /** The time it is for every change and for what waits. */
    var now: Instant = Instant.EPOCH

    fun named(name: String) = named.getValue(name)

    suspend fun publish() {
        published = realm.publishToEngine().execution
    }

    /**
     * Runs the changes [name] for [who], which give back what they [keeps]. What happens while they run for the first time is
     * [meanwhile], which gets what they read from, and [beforeCommit] once they ran.
     */
    suspend fun act(
        name: String,
        who: Protagonist = ALICE,
        keeps: Set<String> = emptySet(),
        meanwhile: suspend (StoredView) -> Unit = {},
        beforeCommit: suspend () -> Unit = {},
    ): Attempt {
        val values = checkNotNull(published)
        val at = ValueLocation(resource = named(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(who)
        val codec = StoredCodec(values.catalog, values.bindings)
        val owner = codec.encode(who).ownerKey()
        store.admit(owner)
        // Whoever makes a change says once who it is for and what they had seen, however often the realm evaluates it.
        val submitted = mapOf(owner to checkNotNull(store.lifetime(owner)))
        val seen = store.follow("engine", emptyList(), emptySet()).sequence
        val changes = codec.encode((values.read(at, mapOf(event)) as Changes).copy(keeps = keeps))
        val run = WriteRun("write:${++runs}", now)

        suspend fun evaluated(during: suspend (StoredView) -> Unit = {}): StoredEvaluation {
            val view = store.view("first", submitted, seen = seen)
            during(view)
            view.execute(codec, changes, run, values)
            return view.result()
        }

        var result = evaluated(meanwhile)
        beforeCommit()
        while (true) {
            when (val commit = store.commit(StoredSubmission("engine", writes + 1), result)) {
                is StoredCommit.Decided -> return commit.decision.also { writes++ }
                StoredCommit.Retry -> result = evaluated()
                StoredCommit.OutOfOrder -> error("The changes $name were handed in out of order")
            }
        }
    }

    /** Resets [who], which no requirement may refuse. */
    suspend fun reset(who: Protagonist) {
        reset(who, WhenRefused.BLOCK) shouldBe ResetOutcome.Done(emptyMap())
    }

    /** Resets [who] but for what is refused, and gives each variable that kept a row for what its requirement says. */
    suspend fun resetKeeping(who: Protagonist): Map<String, String> =
        reset(who, WhenRefused.KEEP).shouldBeInstanceOf<ResetOutcome.Done>().kept.named()

    /** What blocks a reset of [who], as [resetKeeping] gives it. */
    suspend fun blocked(who: Protagonist): Map<String, String> =
        reset(who, WhenRefused.BLOCK).shouldBeInstanceOf<ResetOutcome.Blocked>().kept.named()

    suspend fun reset(
        who: Protagonist,
        refused: WhenRefused,
    ): ResetOutcome {
        val values = checkNotNull(published)
        val codec = StoredCodec(values.catalog, values.bindings)
        val owner = codec.encode(who).ownerKey()
        val run = WriteRun("reset:${++runs}", now)
        return store.reset(owner, checkNotNull(store.lifetime(owner)), refused, run) { read -> read(codec, values) }
    }

    private fun Map<StoredAddress, String>.named(): Map<String, String> {
        val values = checkNotNull(published)
        val codec = StoredCodec(values.catalog, values.bindings)
        val names = named.entries.associate { (name, id) -> id to name }
        return entries.associate { (row, says) ->
            names.getValue((codec.place(row.wire()).declaration as Declaration.Content).resource.toSkir()) to says
        }
    }

    /** Takes everything of [who] as a game test does before it begins, after which they can go on. */
    fun wipe(who: Protagonist) = purge(who, forget = false)

    /** The lifetime the realm gave [who], or null when it does not know them any more. */
    fun lifetime(who: Protagonist): String? {
        val values = checkNotNull(published)
        return store.lifetime(StoredCodec(values.catalog, values.bindings).encode(who).ownerKey())
    }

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
        val active = chainCatalog.activate("kept")
        active.owner.use {
            active.lease.use { lease ->
                val clock = Clock.fixed(now, ZoneOffset.UTC)
                StoredRuleRuntime(store, lease as RealmCatalogLease, published = { _, _ -> values }, clock = clock).use { runtime ->
                    withTimeout(10_000) { while (runtime.step()) Unit }
                }
            }
        }
    }

    /** What waits for a server to start its links, by the name of the event, with the names of what each link is given. */
    fun waiting(): List<Pair<String, Set<String>>> {
        val values = checkNotNull(published)
        val names = named.entries.associate { (name, id) -> id to name }
        return store.waiting(StoredCodec(values.catalog, values.bindings)).map { names.getValue(it.event.toSkir()) to it.given.keys }
    }

    /** What the links of the players' events are given while [body] runs, each by the name of its event. */
    suspend fun told(body: suspend () -> Unit): List<Pair<String, Set<String>>> =
        coroutineScope {
            val names = named.entries.associate { (name, id) -> id.value to name }
            val told = mutableListOf<Pair<String, Set<String>>>()
            val listening =
                launch(Dispatchers.Unconfined, CoroutineStart.UNDISPATCHED) {
                    store.outcomes.collect { told += names.getValue(it.event.entry.resource.value) to it.event.given.keys }
                }
            body()
            listening.cancelAndJoin()
            told
        }

    /** Every refusal of what ran by itself. */
    val refusals: List<String> get() = store.refusals(10).map { it.reason }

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

    /** The edit after which the variable [name] has one more key, which is as the last one of [like] and has the id [ADDED]. */
    fun addingKey(
        name: String,
        like: String,
    ): EditIntent {
        val last = realm.keysOf(named(name)).last().id
        val key = realm.keysOf(named(like)).last().copy(id = ADDED)
        return EditIntent.createInsert(at = ValueLocation.of(named(name), KEYS), after = last, item = key)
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
    ): JsonElement? = store.get(address(name, key))

    /** Where the variable [name] is stored for [key]. */
    fun address(
        name: String,
        key: Any,
    ): StoredAddress {
        val values = checkNotNull(published)
        return StoredCodec(values.catalog, values.bindings).wire(place(name, key)).address()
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

/**
 * An event that runs the changes [act] for each change of [variable] that [condition] is true for or, with a [deadline],
 * once the moment that says has passed. Its links lead to an entry that runs when [after] is true.
 */
internal class Followed(
    val variable: String,
    val act: String,
    val condition: String? = null,
    val deadline: String? = null,
    val after: String? = null,
)

/** A Definition of [type] with the formula [source]: it is that function, or gives what that works out. */
internal class KeptFunction(
    val type: TypeUse,
    val source: String,
) {
    /** What the Definition holds when its formula names what is [named]. */
    fun value(named: Map<String, ResourceId>): Var<Any?, DefinitionScope> {
        val formula = boundFormula(source, named)
        return if (type is TypeUse.FunctionWrapper) Var.Value(formula) else Var.Computed(formula)
    }
}

/** Variables that each hold a whole number for their keys. */
internal fun numbers(variables: Map<String, List<Parameter>>): ((String) -> ResourceId) -> Map<String, KeptVariable> =
    { variables.mapValues { (_, keys) -> KeptVariable(keys) } }

/** What a realm has beside its variables: [entries] by id, the type "mood" of [moods], the [functions] and the events [follows]. */
internal class KeptBeside(
    val entries: List<String> = emptyList(),
    val moods: ContentTypes? = null,
    val functions: ((String) -> ResourceId) -> Map<String, KeptFunction> = { emptyMap() },
    val follows: ((String) -> ResourceId) -> Map<String, Followed> = { emptyMap() },
)

/**
 * Runs [body] on a realm that published [variables], which can name each other, what is [beside] them, and the changes
 * [acts]. A change that ends something empties at most [emptiedAtOnce] rows itself.
 */
internal suspend fun keeping(
    name: String,
    variables: ((String) -> ResourceId) -> Map<String, KeptVariable>,
    acts: Map<String, String>,
    beside: KeptBeside = KeptBeside(),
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
                        for (entry in beside.entries) named[entry] = elements.fixtureStaticEntry(entry) { this.name(entry) }.id.toSkir()
                        beside.moods?.let {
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
                        for ((key, function) in beside.functions(named::getValue)) {
                            named[key] =
                                elements
                                    .definition<Any?>(key, function.type) {
                                        this.name(key)
                                        value(function.value(named))
                                    }.id
                                    .toSkir()
                        }
                    }
                    pages.sequencePage("acts") {
                        for ((act, source) in acts) named[act] = elements.act(act, source, named).id.toSkir()
                        for ((name, event) in beside.follows(named::getValue)) named[name] = elements.event(name, event, named).id.toSkir()
                    }
                }
            }
        }
    withSetup(page, catalog = chainCatalog) {
        // A rule can name what reads its own variable, so all of that is there first.
        for ((variable, rules) in ruled) commit(ruling(named, variable, rules)).shouldBeCommitted()
        settle()
        storedDatabase("first", emptiedAtOnce = emptiedAtOnce) { store -> body(Kept(this, named, store).also { it.publish() }) }
    }
}

internal val ADDED = ItemId(value = "added")
internal val KEYS = ValuePath.root.field("keys")

/** The keys of the variable [resource] as saved, each with the id it keeps. */
internal fun RealmFixture.keysOf(resource: ResourceId): List<ListItem> =
    (record(resource).valueAt(KEYS)?.unwrapNamed() as DataValue.ListValueWrapper).value.items

/** An event called [name] that makes the changes [source], which read what is [named]. */
private fun SetupList<SequenceEntry>.act(
    name: String,
    source: String,
    named: Map<String, ResourceId>,
): SetupHandle<*> =
    eventEntry<FixtureHappening>(name, FixtureHappeningDefinition.id.use()) {
        this.name(name)
        changes(Var.Computed(boundFormula(source, named)))
    }

/** An event called [name] on the variable that [followed] says, or on a moment of it, which reads what is [named]. */
private fun SetupList<SequenceEntry>.event(
    name: String,
    followed: Followed,
    named: Map<String, ResourceId>,
): SetupHandle<*> {
    val about = named.getValue(followed.variable)
    val type = TypeDefinitionId.derived(about, "T").use()
    val act = boundFormula(followed.act, named)
    val moment = followed.deadline
    val links =
        listOfNotNull(followed.after).map { linkTo(step("after $name", condition = Var.Computed(boundFormula(it, named)))) }
    if (moment != null) {
        return deadlineEventEntry<Any, Any>(name, ScalarKind.UNIT.use, type) {
            this.name(name)
            variable = SetupHandle(about.toResourceId())
            deadline(Var.Computed(boundFormula(moment, named)))
            triggers(links)
            changes(Var.Computed(act))
        }
    }
    return variableEventEntry<Any, Any>(name, ScalarKind.UNIT.use, type) {
        this.name(name)
        variable = SetupHandle(about.toResourceId())
        followed.condition?.let { condition(Var.Computed(boundFormula(it, named))) }
        triggers(links)
        changes(Var.Computed(act))
    }
}
