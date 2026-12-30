package com.typewritermc.realm.storage

import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.eventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.runsWhen
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.overrides.during
import com.typewritermc.engine.overrides.name
import com.typewritermc.engine.overrides.overrideEntry
import com.typewritermc.engine.overrides.result
import com.typewritermc.engine.pages.SequenceEntryDefinition
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.requirements
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.events.ChosenOverrides
import com.typewritermc.events.RunsWhen
import com.typewritermc.events.VariableOverride
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.formula.chain.chained
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.execution.ExecutionValues
import com.typewritermc.formula.execution.toldOf
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.InstancePath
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
import com.typewritermc.stored.LeaveOverrides
import com.typewritermc.stored.OverrideInForce
import com.typewritermc.stored.Requirement
import com.typewritermc.stored.ServerRun
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.TellOverrides
import com.typewritermc.stored.ToldOverrides
import com.typewritermc.stored.ToldValue
import com.typewritermc.stored.TurnServerOff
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

private val LOBBY = ServerRun(Engine(EngineId("lobby")), "first")
private val ARENA = ServerRun(Engine(EngineId("arena")), "first")

private typealias Overrides = Map<String, Ref<ChosenOverrides.Event, VariableOverride<*>>>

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
    val servers = listOf(LOBBY, ARENA).map { codec.encode(it.engine).ownerKey() }

    /** Commits the changes of the event entry [name] for the hunter. */
    suspend fun act(name: String) {
        val values = current()
        val at = ValueLocation(resource = hunt.named(name), path = EventEntryFields.changes.path)
        val event = OutputName(at.resource.toResourceId(), "event").slot to FixtureHappening(HUNTER)
        commit(values.read(at, mapOf(event)) as Changes)
    }

    /** Has [server] tell that `kills` reads as [value] for the hunter because of the overrides [because], or as saved without them. */
    suspend fun tell(
        value: Int,
        vararg because: String,
        server: ServerRun = LOBBY,
    ) {
        val read =
            ToldValue(
                DataValue.serializer.toJsonCode(DataValue.IntegerWrapper("$value")),
                because.map {
                    OverrideInForce(hunt.named(it).toResourceId(), InstancePath())
                },
            )
        val values = if (because.isEmpty()) emptyMap() else mapOf("" to read)
        commit(TellOverrides(server, listOf(ToldOverrides(checkNotNull(toldOf(place("kills", HUNTER))), listOf(server), values))))
    }

    suspend fun leave() = commit(LeaveOverrides(LOBBY, listOf(checkNotNull(toldOf(place("kills", HUNTER))))))

    suspend fun stop() = commit(TurnServerOff(LOBBY))

    suspend fun clear(name: String) = commit(ClearVariable(HUNTER, hunt.named(name).value))

    private suspend fun commit(write: Write) {
        val values = current()
        val seen = store.follow("engine", emptyList(), emptySet()).sequence
        val view =
            store.view(
                checkNotNull(store.publication()),
                (servers + owner).associateWith { checkNotNull(store.lifetime(it)) },
                seen = seen,
            )
        val active = StoredCodec(values.catalog, values.bindings)
        view.execute(active, active.encode(write), WriteRun("write:${++writes}", java.time.Instant.now()), values)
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
    reward: String = "everyone += value\ntrophies += 1",
    /** What starts the events, given the overrides `rage` and `calm` of `kills`. */
    runs: (Overrides) -> RunsWhen = { RunsWhen.ReadsDifferently },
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
                    val chosen =
                        pages.manifestPage("overrides") {
                            val overrides =
                                listOf("rage", "calm").associateWith { key ->
                                    elements.overrideEntry<Int>(key, intUse) {
                                        this.name(key)
                                        variable = stored.first
                                        during(Var.Value(true))
                                        result(Var.Computed(Formula("value")))
                                    }
                                }
                            overrides.forEach { (key, override) -> named[key] = override.id.toSkir() }
                            runs(overrides.mapValues { (_, override) -> Ref(override.id) })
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
                                    runsWhen(chosen)
                                    condition(Var.Computed(Formula(rewarded)))
                                    changes(Var.Computed(Formula(reward)))
                                }.id
                                .toSkir()
                        named["round"] =
                            elements
                                .variableEventEntry<Unit, Int>("round", skirout.editor.v1.type_catalog.ScalarKind.UNIT.use, intUse) {
                                    this.name("round")
                                    variable = stored.second
                                    runsWhen(if (chosen == RunsWhen.Saved) chosen else RunsWhen.ReadsDifferently)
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
                    realm.servers.forEach(store::admit)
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
                    view.subscribe(row, StoredFollowing(setOf(row), listOf(hunt.named("hundred").chained)))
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

    test("starting to hold a value that reads the same is no change, unless the event asks for what is saved") {
        hunting("held-same") { hunt ->
            hunt.onRealm {
                act("hold")
                drain()
                shared("everyone") shouldBe 0
                shared("rounds") shouldBe null
            }
        }
        hunting("held-saved", runs = { RunsWhen.Saved }) { hunt ->
            hunt.onRealm {
                act("hold")
                drain()
                shared("rounds") shouldBe 0
                act("hold")
                drain() shouldBe 0
            }
        }
    }

    test("an override that changes what a variable reads as starts its event, also when it ends, and a save it hides does not") {
        hunting("overridden", rewarded = "true", reward = "everyone += value - previous\ntrophies += 1") { hunt ->
            hunt.onRealm {
                tell(500, "rage")
                drain()
                held("trophies") shouldBe 1
                shared("everyone") shouldBe 460
                tell(500, "rage", "calm")
                act("hunt")
                drain()
                held("kills") shouldBe 100
                held("trophies") shouldBe 1

                tell(0)
                drain()
                held("trophies") shouldBe 2
                shared("everyone") shouldBe 60
            }
        }
    }

    test("an event for what is saved runs for a save an override hides, with the saved values, and never for the override") {
        hunting("saved", reward = "trophies += value + previous", runs = { RunsWhen.Saved }) { hunt ->
            hunt.onRealm {
                tell(500, "rage")
                drain()
                held("trophies") shouldBe null
                act("hunt")
                drain()
                held("trophies") shouldBe 140
            }
        }
    }

    test("an event for the begin or the end of an override runs for the first and the last of any, or for the one it names") {
        val expected =
            mapOf<String, Pair<(Overrides) -> RunsWhen, List<Int?>>>(
                "begins" to Pair({ RunsWhen.OverrideBegins() }, listOf(1, 1, 1, 1)),
                "ends" to Pair({ RunsWhen.OverrideEnds() }, listOf(null, null, null, 1)),
                "calm-begins" to Pair({ RunsWhen.OverrideBegins(it["calm"]) }, listOf(null, 1, 1, 1)),
                "rage-ends" to Pair({ RunsWhen.OverrideEnds(it["rage"]) }, listOf(null, null, 1, 1)),
            )
        for ((name, expectation) in expected) {
            val (runs, trophies) = expectation
            hunting(name, rewarded = "true", runs = runs) { hunt ->
                hunt.onRealm {
                    // The value stays the same, since this is about the overrides alone.
                    val told = listOf(listOf("rage"), listOf("rage", "calm"), listOf("calm"), emptyList())
                    told.map {
                        tell(40, *it.toTypedArray())
                        act("hunt")
                        drain()
                        held("trophies")
                    } shouldBe trophies
                }
            }
        }
    }

    test("a server that stops or loses its player starts nothing, and what it says when it is back starts what differs from before") {
        hunting("server", rewarded = "true", reward = "trophies += value") { hunt ->
            hunt.onRealm {
                tell(500, "rage")
                drain()
                held("trophies") shouldBe 500

                stop()
                drain()
                val back = LOBBY.copy(run = "second")
                tell(500, "rage", server = back)
                drain()
                held("trophies") shouldBe 500
                tell(3, "rage", server = back)
                drain()
                held("trophies") shouldBe 503
            }
            hunt.onRealm {
                tell(500, "rage")
                leave()
                drain()
                held("trophies") shouldBe 500
                // Nothing told counts now, so a save is seen again.
                act("hunt")
                drain()
                held("trophies") shouldBe 600
            }
        }
    }

    test("what a server told counts until the last one that says the same stops") {
        hunting("servers", rewarded = "true", reward = "trophies += value") { hunt ->
            hunt.onRealm {
                for (server in listOf(LOBBY, ARENA)) tell(500, "rage", server = server)
                stop()
                act("hunt")
                drain()
                held("trophies") shouldBe 500
            }
        }
    }

    test("an event reads the overridden value by name in its condition and with current in its changes, and the saved one with saved") {
        hunting(
            "read",
            rewarded = "kills > kills.saved && kills.overridden == 500",
            reward = "everyone += kills\ntrophies += kills.current",
            runs = { RunsWhen.Saved },
        ) { hunt ->
            hunt.onRealm {
                act("hunt")
                drain()
                held("trophies") shouldBe null
                tell(500, "rage")
                act("lose")
                drain()
                held("trophies") shouldBe 500
                shared("everyone") shouldBe 40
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
