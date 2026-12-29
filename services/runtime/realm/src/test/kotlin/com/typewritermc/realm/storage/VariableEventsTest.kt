package com.typewritermc.realm.storage

import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.SequenceEntryDefinition
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.identity.PROTAGONIST_TYPE_ID
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookImport
import com.typewritermc.library.BookSetup
import com.typewritermc.library.Imports
import com.typewritermc.library.book
import com.typewritermc.library.condition
import com.typewritermc.library.imports
import com.typewritermc.library.library
import com.typewritermc.realm.catalog.RealmCatalogLease
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.boundFormula
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.publishToEngine
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Committed
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.Write
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.ClearVariable
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.Ref
import com.typewritermc.types.catalog.Fit
import com.typewritermc.types.catalog.fits
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.ints.shouldBeInRange
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.NamedTypeUse
import skirout.editor.v1.type_catalog.ResourceMatch
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

private val HUNTER = Protagonist(PrincipalId("minecraft", "hunter"))
private val CHAMPION = Protagonist(PrincipalId("minecraft", "champion"))

/** The published hunt, and what each of its parts is called there. */
private class Hunt(
    val published: ExecutionValues,
    private val named: Map<String, ResourceId>,
) {
    fun named(name: String) = named.getValue(name)

    /** This publication without the entry [name]. */
    fun without(name: String) =
        ExecutionValues(
            published.records - named(name),
            published.exports,
            published.catalog,
            published.bindings,
            published.functions,
            published.typeNames,
            published.typeExtensions,
            outputs = published.outputs,
        )
}

/** A realm that stores what a hunter does and runs the hunt's events, while no engine watches. */
private class HuntingRealm(
    private val hunt: Hunt,
    val store: StoredRepository,
    private val runtime: StoredRuleRuntime,
    private val current: () -> ExecutionValues,
) {
    private var writes = 0L
    private val codec = StoredCodec(hunt.published.catalog, hunt.published.bindings)
    val owner = codec.encode(HUNTER).ownerKey()
    val champion = codec.encode(CHAMPION).ownerKey()

    /** Commits the changes of the event entry [name] for the hunter. */
    suspend fun act(name: String) {
        val values = current()
        val at = ValueLocation(resource = hunt.named(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(HUNTER)
        commit(values.read(at, mapOf(event)) as Changes)
    }

    suspend fun clear(name: String) = commit(ClearVariable(HUNTER, hunt.named(name).value))

    private suspend fun commit(write: Write) {
        val values = current()
        val seen = store.follow("engine", emptyList(), emptySet()).sequence
        val view = store.view(checkNotNull(store.publication()), mapOf(owner to checkNotNull(store.lifetime(owner))), seen = seen)
        val active = StoredCodec(values.catalog, values.bindings)
        view.execute(active, active.encode(write), WriteRun("write:${++writes}", java.time.Instant.EPOCH), values)
        store.commit(StoredSubmission("engine", writes), view.result()) shouldBe StoredCommit.Decided(Committed)
    }

    /** Runs what waits, giving how much there was. */
    suspend fun drain(): Int = withTimeout(10_000) { generateSequence(0) { it + 1 }.first { !runtime.step() } }

    fun held(
        name: String,
        by: Protagonist = HUNTER,
    ): Any? = stored(place(name, by))

    private fun place(
        name: String,
        by: Protagonist,
    ) = variableValue(ResourceIdentity<Variable<Protagonist, Int>>(hunt.named(name).toResourceId()), by).place

    /** Where the variable [name] is stored for the hunter. */
    fun address(name: String): StoredAddress = codec.wire(place(name, HUNTER)).address()

    /** The events whose links wait for a server. */
    fun waiting() = store.waiting(codec).map { it.event.toSkir() }

    fun shared(name: String): Any? =
        stored(variableValue(ResourceIdentity<Variable<Unit, Int>>(hunt.named(name).toResourceId()), Unit).place)

    private fun stored(place: com.typewritermc.stored.Place): Any? {
        val row = store.get(codec.wire(place).address()) ?: return null
        return hunt.published.decode(place.declaration as Declaration.Content, DataValue.serializer.fromJson(row))
    }
}

private suspend fun hunting(
    name: String,
    trophies: List<Requirement<Int>> = emptyList(),
    start: Var<Int, DefinitionScope> = Var.Value(40),
    rewarded: String = "previous < 100 and value >= 100",
    book: BookSetup.(Map<String, ResourceId>) -> Unit = {},
    body: suspend (Hunt) -> Unit,
) {
    val named = linkedMapOf<String, ResourceId>()
    val page =
        setup(name) {
            library {
                books.book("camp") {
                    pages.staticPage("rest") {
                        named["tired"] =
                            elements
                                .variable<Protagonist, Int>("tired", ProtagonistDefinition.id.use(), intUse) {
                                    keys(perPlayer)
                                    this.name("tired")
                                    holds(oneValue(intUse, Var.Value(0)))
                                }.id
                                .toSkir()
                    }
                }
                val camp = books.idOf("camp")
                books.book("hunt") {
                    imports(Imports(books = listOf(BookImport(Ref(camp)))))
                    book(named)
                    val stored =
                        pages.staticPage("score") {
                            val kills =
                                elements.variable<Protagonist, Int>("kills", ProtagonistDefinition.id.use(), intUse) {
                                    keys(perPlayer)
                                    this.name("kills")
                                    holds(oneValue(intUse, start))
                                }
                            named["kills"] = kills.id.toSkir()
                            named["trophies"] =
                                elements
                                    .variable<Protagonist, Int>("trophies", ProtagonistDefinition.id.use(), intUse) {
                                        keys(perPlayer)
                                        this.name("trophies")
                                        holds(oneValue(intUse, Var.Value(0)))
                                        requirements(trophies)
                                    }.id
                                    .toSkir()
                            val everyone =
                                elements.variable<Unit, Int>("everyone", skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, intUse) {
                                    this.name("everyone")
                                    holds(oneValue(intUse, Var.Value(0)))
                                }
                            named["everyone"] = everyone.id.toSkir()
                            named["champion"] =
                                elements
                                    .variable<Unit, Protagonist>(
                                        "champion",
                                        skirout.editor.v1.type_catalog.ScalarKind.UNIT.use,
                                        ProtagonistDefinition.id.use(),
                                    ) {
                                        this.name("champion")
                                        holds(oneValue(ProtagonistDefinition.id.use(), Var.Value(CHAMPION)))
                                    }.id
                                    .toSkir()
                            named["rounds"] =
                                elements
                                    .variable<Unit, Int>("rounds", skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, intUse) {
                                        this.name("rounds")
                                        holds(oneValue(intUse, Var.Value(0)))
                                    }.id
                                    .toSkir()
                            kills to everyone
                        }
                    pages.sequencePage("events") {
                        val acts =
                            mapOf(
                                "hunt" to "kills += 60",
                                "lose" to "kills -= 60",
                                "cheer" to "everyone += 1",
                                "hold" to "everyone += 0",
                                "tire" to "tired += 1",
                                "praise" to "champion.trophies += champion.kills + 5",
                            )
                        for ((act, source) in acts) {
                            named[act] =
                                elements
                                    .eventEntry<FixtureHappening>(act, FixtureHappeningDefinition.id.use()) {
                                        this.name(act)
                                        changes(Var.Computed(boundFormula(source, named)))
                                    }.id
                                    .toSkir()
                        }
                        named["hundred"] =
                            elements
                                .variableEventEntry<Protagonist, Int>("hundred", ProtagonistDefinition.id.use(), intUse) {
                                    this.name("hundred")
                                    variable = stored.first
                                    condition(Var.Computed(Formula(rewarded)))
                                    changes(Var.Computed(Formula("everyone += value\ntrophies += 1")))
                                }.id
                                .toSkir()
                        named["round"] =
                            elements
                                .variableEventEntry<Unit, Int>("round", skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, intUse) {
                                    this.name("round")
                                    variable = stored.second
                                    changes(Var.Computed(Formula("rounds += value - previous")))
                                }.id
                                .toSkir()
                    }
                }
            }
        }
    withSetup(page, catalog = routeFixtureCatalog) {
        settle()
        body(Hunt(publishToEngine().execution, named))
    }
}

/** Runs [body] on a realm whose publication "first" is [first], and whose every later one is the whole hunt. */
private suspend fun Hunt.onRealm(
    first: ExecutionValues = published,
    later: ExecutionValues = published,
    keptRefusals: Int = 10,
    body: suspend HuntingRealm.() -> Unit,
) {
    val active = routeFixtureCatalog.activate("variable-events")
    active.owner.use {
        active.lease.use { lease ->
            storedDatabase("first", keptRefusals) { store ->
                val values = { publication: String? -> if (publication == "first") first else later }
                StoredRuleRuntime(store, lease as RealmCatalogLease, published = { id, _ -> values(id) }).use { runtime ->
                    runtime.install("first")
                    val realm = HuntingRealm(this, store, runtime) { values(store.publication()) }
                    store.admit(realm.owner)
                    store.admit(realm.champion)
                    realm.drain()
                    realm.body()
                }
            }
        }
    }
}

/** What the realm makes of entries that follow a variable, with no engine there to see it change. */
val VariableEventsTest by testSuite {
    test("a threshold crossed for a moment is rewarded once, from the values of the write that crossed it") {
        hunting("brief") { hunt ->
            hunt.onRealm {
                act("hunt")
                act("lose")
                drain()
                held("kills") shouldBe 40
                held("trophies") shouldBe 1
                shared("everyone") shouldBe 100
                // What the event wrote is a change too, which the event of that variable saw.
                shared("rounds") shouldBe 100
                drain()
                held("trophies") shouldBe 1
            }
        }
    }

    test("a change writes what is kept for a player it reads from a variable, and leaves its own player alone") {
        hunting("praised") { hunt ->
            hunt.onRealm {
                act("praise")
                held("trophies", CHAMPION) shouldBe 45
                held("trophies") shouldBe null
            }
        }
    }

    test("the links of a change everyone shares wait for a server, once for each change, and those of a player's change never do") {
        hunting("shared-links") { hunt ->
            hunt.onRealm {
                act("cheer")
                drain()
                waiting() shouldBe listOf(hunt.named("round"))
                // The event of the hunter runs and changes what everyone shares.
                act("hunt")
                drain()
                held("trophies") shouldBe 1
                waiting() shouldBe List(2) { hunt.named("round") }
            }
        }
    }

    test("an event about a key of a type that is no longer installed is refused once with why, and is nothing once it is deleted") {
        for (deleted in listOf(false, true)) {
            hunting("unknown-key-$deleted") { hunt ->
                hunt.onRealm(first = if (deleted) hunt.without("hundred") else hunt.published) {
                    act("hunt")
                    drain()
                    val unknown = owner.replace(PROTAGONIST_TYPE_ID, PROTAGONIST_TYPE_ID.reversed())
                    // They joined while their type was still installed.
                    store.admit(unknown)
                    store.acknowledge(store.invalidations(1).single().id)
                    val row = address("kills").let { kills -> StoredAddress(kills.declaration, kills.keys.mapValues { setOf(unknown) }) }
                    val view = store.view("first", emptyMap())
                    view.set(row, store.get(address("kills")))
                    view.subscribe(row, StoredFollowing(listOf(StoredFollower(hunt.named("hundred").value))))
                    store.commit(StoredSubmission("other", 1), view.result()) shouldBe StoredCommit.Decided(Committed)
                    drain()
                    val said = store.refusals(10).map { "Invalid stored payload" in it.reason }
                    said shouldBe if (deleted) emptyList() else listOf(true)
                    for (act in listOf("lose", "hunt")) act(act)
                    drain()
                    held("trophies") shouldBe if (deleted) null else 2
                }
            }
        }
    }

    test("a condition that rolls does so again for every change") {
        hunting("lucky", rewarded = "chance(0.5)") { hunt ->
            hunt.onRealm {
                val changes = 32
                repeat(changes) { act("hunt") }
                drain()
                (held("trophies") as Int) shouldBeInRange 1..<changes
            }
        }
    }

    test("starting to hold a value is a change, also when it reads the same, and holding it again is not") {
        hunting("held") { hunt ->
            hunt.onRealm {
                act("hold")
                drain()
                shared("rounds") shouldBe 0
                act("hold")
                drain() shouldBe 0
            }
        }
    }

    test("an event runs for the changes made while it was published, and only while it still is") {
        hunting("turnover") { hunt ->
            hunt.onRealm(first = hunt.without("hundred")) {
                act("hunt")
                store.publication("second")
                drain()
                held("trophies") shouldBe null
            }
            hunt.onRealm(later = hunt.without("hundred")) {
                act("hunt")
                store.publication("second")
                drain()
                held("trophies") shouldBe null
            }
        }
    }

    test("a value nothing was held for is what it read as at the change, however late the event runs") {
        hunting("start", start = Var.Computed(Formula("40 + everyone * 100"))) { hunt ->
            hunt.onRealm {
                act("hunt")
                act("cheer")
                drain()
                held("trophies") shouldBe 1
            }
        }
    }

    test("clearing a value is a change to what it reads as without it") {
        hunting("cleared", start = Var.Value(140)) { hunt ->
            hunt.onRealm {
                act("lose")
                drain()
                held("trophies") shouldBe null
                clear("kills")
                drain()
                held("trophies") shouldBe 1
                held("kills") shouldBe null
            }
        }
    }

    test("a published event is an entry for whoever asks for entries") {
        hunting("entry") { hunt ->
            val entries = ResourceMatch.TypeWrapper(NamedTypeUse(definition = SequenceEntryDefinition.id, arguments = emptyList()))
            val event = hunt.published.records.getValue(hunt.named("hundred"))
            hunt.published.catalog.fits(event.configuration, entries, owner = null) shouldBe Fit.YES
        }
    }

    test("a reset ends what a change still had to start, and starts nothing itself") {
        hunting("reset") { hunt ->
            hunt.onRealm {
                act("hunt")
                store.purge(owner, forget = false) shouldBe true
                drain()
                held("kills") shouldBe null
                held("trophies") shouldBe null
                shared("everyone") shouldBe null
            }
        }
    }

    test("refused changes keep nothing but their reason") {
        val full = listOf(Requirement<Int>(Var.Computed(Formula("value < 1")), Var.Value("The wall is full")))
        hunting("refused", trophies = full) { hunt ->
            hunt.onRealm {
                act("hunt")
                drain()
                shared("everyone") shouldBe null
                held("trophies") shouldBe null
                store.refusals(10).map { it.reason } shouldBe listOf("The wall is full")
            }
        }
    }

    test("a book opens and closes its events by what the player holds, and what everyone shares has no player to close it for") {
        hunting("closing", book = { condition(Var.Computed(boundFormula("tired < 1", it))) }) { hunt ->
            hunt.onRealm {
                act("hunt")
                drain()
                held("trophies") shouldBe 1
                act("tire")
                act("lose")
                act("hunt")
                act("cheer")
                drain()
                held("trophies") shouldBe 1
                shared("rounds") shouldBe 101
                store.refusals(10).shouldBeEmpty()
            }
        }
    }
}
