package com.typewritermc.realm.storage

import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.field
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.Variable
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
import com.typewritermc.setup.setup
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Decision
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Refused
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testing.routes.fixtureStaticEntry
import com.typewritermc.testing.routes.name
import com.typewritermc.testkit.setup.SetupHolds
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.ListItem
import skirout.editor.v1.type_catalog.ScalarKind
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
    private var writes = 0L
    var published: ExecutionValues? = null

    fun named(name: String) = named.getValue(name)

    suspend fun publish() {
        published = realm.publishToEngine().execution
    }

    /** Runs the changes [name] for [who]. */
    suspend fun act(
        name: String,
        who: Protagonist = ALICE,
    ): Decision {
        val values = checkNotNull(published)
        val at = ValueLocation(resource = named(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(who)
        val codec = StoredCodec(values.catalog, values.bindings)
        val owner = codec.encode(who).ownerKey()
        store.admit(owner)
        val seen = store.follow("engine", emptyList(), emptySet()).sequence
        val view = store.view("first", mapOf(owner to checkNotNull(store.lifetime(owner))), seen = seen)
        view.execute(codec, codec.encode(values.read(at, mapOf(event)) as Changes), WriteRun("write:${++writes}", Instant.EPOCH), values)
        return (store.commit(StoredSubmission("engine", writes), view.result()) as StoredCommit.Decided).decision
    }

    /** Resets [who], which ends every row that is theirs. */
    fun reset(who: Protagonist) {
        val values = checkNotNull(published)
        store.purge(StoredCodec(values.catalog, values.bindings).encode(who).ownerKey(), forget = false) shouldBe true
    }

    /** What the variable [name] keeps for [key], or null when nothing is stored for it. */
    fun held(
        name: String,
        key: Any = Unit,
    ): Any? {
        val values = checkNotNull(published)
        val place = variableValue(ResourceIdentity<Variable<Any, Int>>(named(name).toResourceId()), key).place
        val row = store.get(StoredCodec(values.catalog, values.bindings).wire(place).address()) ?: return null
        return values.decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
    }
}

/** One variable of the page, for each set of [keys]. */
internal class KeptVariable(
    val keys: List<Parameter> = emptyList(),
    val holds: SetupHolds = oneValue(intUse, Var.Value(0)),
    val requirements: List<Requirement<Any>> = emptyList(),
)

/** Variables that each hold a whole number for their keys. */
internal fun numbers(variables: Map<String, List<Parameter>>): ((String) -> ResourceId) -> Map<String, KeptVariable> =
    { variables.mapValues { (_, keys) -> KeptVariable(keys) } }

/**
 * Runs [body] on a realm that published [variables], which can name each other, the type "mood" of [moods] and the [entries]
 * by id, and the changes [acts].
 */
internal suspend fun keeping(
    name: String,
    variables: ((String) -> ResourceId) -> Map<String, KeptVariable>,
    acts: Map<String, String>,
    moods: ContentTypes? = null,
    entries: List<String> = emptyList(),
    body: suspend RealmFixture.(Kept) -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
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
                        for ((key, variable) in variables { elements.idOf(it).toSkir() }) {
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
                    }
                }
            }
        }
    withSetup(page, catalog = routeFixtureCatalog) {
        settle()
        storedDatabase("first") { store -> body(Kept(this, named, store).also { it.publish() }) }
    }
}
