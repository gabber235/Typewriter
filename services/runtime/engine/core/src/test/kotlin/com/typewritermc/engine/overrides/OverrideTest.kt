package com.typewritermc.engine.overrides

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.append
import com.typewritermc.authoring.of
import com.typewritermc.engine.audiences.audience
import com.typewritermc.engine.audiences.audienceParts
import com.typewritermc.engine.events.DemandGrace
import com.typewritermc.engine.events.EventEntry
import com.typewritermc.engine.events.EventEntryFields
import com.typewritermc.engine.events.FormulaEventEntryFields
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.testing.EventHarness
import com.typewritermc.engine.events.testing.StepsReached
import com.typewritermc.engine.events.testing.protagonist
import com.typewritermc.engine.live.Beats
import com.typewritermc.engine.live.VigorWriter
import com.typewritermc.engine.live.onceTrue
import com.typewritermc.engine.live.vigorFormulas
import com.typewritermc.engine.pages.Variable
import com.typewritermc.engine.pages.variableValue
import com.typewritermc.engine.runtime.testing.edge
import com.typewritermc.engine.runtime.testing.key
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.probe
import com.typewritermc.engine.values.EngineGraph
import com.typewritermc.engine.values.EngineState
import com.typewritermc.engine.values.askedOf
import com.typewritermc.engine.values.testing.FormulaPublication
import com.typewritermc.engine.values.testing.PublishedResource
import com.typewritermc.engine.values.testing.Said
import com.typewritermc.engine.values.testing.book
import com.typewritermc.engine.values.testing.definition
import com.typewritermc.engine.values.testing.formula
import com.typewritermc.engine.values.testing.instant
import com.typewritermc.engine.values.testing.int
import com.typewritermc.engine.values.testing.manifestPage
import com.typewritermc.engine.values.testing.override
import com.typewritermc.engine.values.testing.priorities
import com.typewritermc.engine.values.testing.saidEntry
import com.typewritermc.engine.values.testing.text
import com.typewritermc.engine.values.testing.things
import com.typewritermc.engine.values.testing.variable
import com.typewritermc.engine.values.valueAt
import com.typewritermc.events.Candidate
import com.typewritermc.events.Context
import com.typewritermc.events.InteractionContext
import com.typewritermc.formula.DefinitionScope
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.encodeRow
import com.typewritermc.formula.execution.thingType
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.InstancePath
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookPages
import com.typewritermc.library.PageElements
import com.typewritermc.stored.Changes
import com.typewritermc.stored.Declaration
import com.typewritermc.stored.EvaluatedWrite
import com.typewritermc.stored.Refused
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.types.ResourceId
import com.typewritermc.types.Type
import com.typewritermc.types.nullable
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.compiled_content.CompiledEdge
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import java.time.Instant
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

private val alex = protagonist("alex")
private val sam = protagonist("sam")
private val player = Parameter("protagonist", Type(ProtagonistDefinition.id.use()))

/** Whether the formula of the entry [entry] holds for [protagonist], as any formula about a player reads its values. */
private data class Holds(
    val entry: String,
    val protagonist: Protagonist,
) : Query<EngineState, Boolean> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Boolean {
        val at = ValueLocation.of(ResourceId(entry).toSkir()).append(FormulaEventEntryFields.formula.path)
        return valueAt(at, reads, entry, InstancePath(), askedOf(protagonist, entry)) == true
    }
}

private fun owns(
    relation: RelationId,
    owner: String,
    owned: String,
) = edge(relation).copy(source = key(owner), target = key(owned))

/** What the realm makes of changes, and whether the chain that ran them waits for that. */
private class DecidedChanges(
    val write: EvaluatedWrite,
    val waits: Boolean,
)

@OptIn(GeneratedSdkApi::class)
val OverrideTest by testSuite {
    /** An engine with [resources] on which [saved] is stored, what the entry [ran] made and nothing else. */
    class Reading(
        vararg resources: PublishedResource,
        edges: List<CompiledEdge> = emptyList(),
        vigor: Double = 20.0,
        vigorOfSam: Double = 20.0,
        saved: Map<String, Any> = emptyMap(),
        ran: String? = null,
    ) : AutoCloseable {
        private val beats = Beats()
        private val writer = VigorWriter(alex to vigor, sam to vigorOfSam)
        private val events = EventHarness(*audienceParts(beats, writer, StepsReached()), held = setOf(alex, sam))

        init {
            val content = FormulaPublication(*resources, edges = edges).content(vigorFormulas)
            val codec = StoredCodec(content.values.catalog, content.values.bindings)
            events.publish(content)
            val variables = resources.filter { it.value is Variable<*, *> }.map { it.id }

            fun address(id: String) = variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId(id)), Unit).place

            fun place(id: String): StoredPlace = codec.wire(address(id))
            val made =
                ran?.let { entry ->
                    val call = Changes(entry, ValuePath.serializer.toJsonCode(EventEntryFields.changes.path), emptyMap())
                    val nothing = StoredView(emptyMap(), emptyMap(), 0, ready = true)
                    codec.probe(codec.encode(call), nothing, WriteRun.first(Instant.EPOCH), content.values).changes
                }
            val rows =
                saved.mapKeys { (id) -> address(id) } + made.orEmpty().mapValues { (_, row) -> checkNotNull(row) }
            val asked = variables.flatMapTo(hashSetOf()) { id -> listOf(place(id), place(id).copy(keys = emptyList())) }
            events.stored(
                asked + rows.keys.map(codec::wire),
                rows.entries.associate { (at, value) -> codec.wire(at) to codec.encodeRow(content.values.execution, at, value) },
            )
        }

        /** Whether [entry] holds for [protagonist] once everything it reads is loaded, which only happens while it is watched. */
        suspend fun holds(
            entry: String,
            protagonist: Protagonist = alex,
        ): Boolean =
            events.observe(Holds(entry, protagonist)).use {
                beat()
                events.read(Holds(entry, protagonist))
            }

        suspend fun vigorOfAlex(vigor: Double) {
            writer.levels[alex] = vigor
            beat()
        }

        /** Alex leaves this server and comes back. */
        suspend fun alexReturns() {
            events.leave(alex)
            beat()
            events.join(alex)
            beat()
        }

        suspend fun later(by: Duration) {
            events.clock += by
            events.second()
            beat()
        }

        private suspend fun beat() {
            beats.beat()
            repeat(3) { events.tick() }
        }

        override fun close() = events.close()
    }

    fun asks(
        id: String,
        source: String,
        vararg names: String,
    ) = onceTrue(id, source, next = "nothing", names = arrayOf(*names))

    test("a variable for everyone reads as its override while that is in force, and as what is saved after") {
        val resources =
            arrayOf(
                variable("gate", text, "closed"),
                variable("plate", int, 0),
                override("opened", "gate", text, formula("\"open\""), during = formula("plate > 0", "plate")),
                asks("open", "gate == \"open\"", "gate"),
                asks("broken", "gate == \"broken\"", "gate"),
            )
        Reading(*resources, saved = mapOf("plate" to 1, "gate" to "broken")).use {
            it.holds("open") shouldBe true
        }
        Reading(*resources, saved = mapOf("gate" to "broken")).use {
            it.holds("broken") shouldBe true
        }
    }

    test("the overrides of one variable change what is saved from the lowest priority to the highest") {
        Reading(
            variable("damage", int, 1),
            override("doubled", "damage", int, formula("value * 2")),
            override("raised", "damage", int, formula("value + 10")),
            *priorities("doubled" to 5, "raised" to 1),
            override("never", "damage", int, formula("1000"), during = formula("false")),
            asks("stacked", "damage == 22", "damage"),
        ).use { it.holds("stacked") shouldBe true }
    }

    test("the priority set closest to an override counts: its own, that of its page, that of its book, that of the realm") {
        // Each override writes its digit behind what the ones below it wrote, so the number says in which order they were.
        fun added(digit: Int) = formula("value * 10 + $digit")
        Reading(
            variable("order", int, 0),
            book("war", Var.Value(true)),
            manifestPage("sieges", book = "war"),
            manifestPage("truces", book = "war"),
            override("own", "order", int, added(1), page = "sieges"),
            override("of the page", "order", int, added(2), page = "sieges"),
            override("of the book", "order", int, added(3), page = "truces"),
            override("of the realm", "order", int, added(4)),
            *priorities("own" to 1, "sieges" to 2, "war" to 3, everywhere = 4),
            asks("ordered", "order == 1234", "order"),
            edges =
                listOf("war" to "sieges", "war" to "truces").map { (book, page) -> owns(BookPages.id, book, page) } +
                    listOf("sieges" to "own", "sieges" to "of the page", "truces" to "of the book")
                        .map { (page, entry) -> owns(PageElements.id, page, entry) },
        ).use { it.holds("ordered") shouldBe true }
    }

    test("a key without a line means every one, and a line means the one it says") {
        val shop = listOf(Parameter("npc", Type(text)))
        Reading(
            variable("shop_open", int, 1, shop),
            override("everywhere", "shop_open", int, formula("value + 1")),
            override("smithy", "shop_open", int, formula("value + 10"), lines = mapOf(0 to (text to formula("\"smith\"")))),
            override("named", "shop_open", int, formula("value + 100"), during = formula("npc == \"baker\"")),
            asks("smith", "shop_open(\"smith\") == 12", "shop_open"),
            asks("baker", "shop_open(\"baker\") == 102", "shop_open"),
        ).use {
            it.holds("smith") shouldBe true
            it.holds("baker") shouldBe true
        }
    }

    test("an override of one field leaves the others of that thing alone") {
        Reading(
            things("Faction", listOf(Parameter("name", Type(text))), mapOf("war_points" to (int to 3), "bank" to (int to 7))),
            override("war", "Faction", int, formula("value * 2"), field = "war_points", lines = mapOf(0 to (text to formula("\"Red\"")))),
            asks("red", "Faction(\"Red\").war_points == 6", "Faction"),
            asks("bank", "Faction(\"Red\").bank == 7", "Faction"),
            asks("blue", "Faction(\"Blue\").war_points == 3", "Faction"),
        ).use {
            it.holds("red") shouldBe true
            it.holds("bank") shouldBe true
            it.holds("blue") shouldBe true
        }
    }

    /**
     * Two parties, `strong` with 12 kills and `weak` with 3, whose bank of 5 is changed by the override [feared]. Each formula
     * that is asked says what one of them has in its bank.
     */
    fun parties(
        feared: PublishedResource,
        vararg asked: PublishedResource,
    ): Reading {
        val party = thingType(ResourceId("Party").toSkir())
        val making = formula("strong = Party(kills = 12)\nweak = Party(kills = 3)", "strong", "Party", "weak", "Party")
        val make = saidEntry("make")
        val changes = (make.value as EventEntry<*>).copy(changes = Var.Computed<Changes, InteractionContext>(making))
        return Reading(
            things("Party", listOf(Parameter("party", Type(IdDefinition.id.use()))), mapOf("kills" to (int to 0), "bank" to (int to 5))),
            variable<Any?>("strong", party.nullable(), null),
            variable<Any?>("weak", party.nullable(), null),
            make.copy(value = changes),
            feared,
            *asked,
            ran = "make",
        )
    }

    test("an override of a thing with an Id reads that thing itself by the name of its key") {
        parties(
            override("feared", "Party", int, formula("value + party.kills"), during = formula("party.kills >= 10"), field = "bank"),
            asks("richer", "strong?.bank == 17", "strong"),
            asks("as before", "weak?.bank == 5", "weak"),
        ).use {
            it.holds("richer") shouldBe true
            it.holds("as before") shouldBe true
        }
    }

    test("the During that Keep Longer counts from reads that thing too") {
        val feared =
            override(
                "feared",
                "Party",
                int,
                formula("0"),
                during = formula("party.kills >= 10 && now < closing", "closing"),
                field = "bank",
                lines = mapOf(0 to (IdDefinition.id.use().nullable() to formula("strong?.party", "strong"))),
                keepLonger = 5.seconds,
            )
        val closing = variable("closing", instant, kotlin.time.Instant.parse("2026-12-24T18:00:02Z"))
        parties(feared, closing, asks("robbed", "strong?.bank == 0", "strong")).use {
            it.holds("robbed") shouldBe true
            it.later(4.seconds)
            it.holds("robbed") shouldBe true
            it.later(5.seconds)
            it.holds("robbed") shouldBe false
        }
    }

    test("an override of a value for each player counts for whom it says, and for nobody its book leaves out") {
        Reading(
            variable("stamina", int, 1, listOf(player)),
            book("hurt", Var.Computed(formula("vigor < 10"))),
            manifestPage("hurt page", book = "hurt"),
            override("tired", "stamina", int, formula("0"), during = formula("vigor < 10")),
            override("nursed", "stamina", int, formula("value + 5"), page = "hurt page"),
            *priorities("nursed" to 1),
            asks("helped", "stamina == 5", "stamina"),
            asks("fine", "stamina == 1", "stamina"),
            vigor = 5.0,
        ).use {
            it.holds("helped", alex) shouldBe true
            it.holds("fine", sam) shouldBe true
            it.vigorOfAlex(20.0)
            it.holds("fine", alex) shouldBe true
        }
    }

    test("an override goes on for its Keep Longer after its During, and ends at once for a player who leaves") {
        Reading(
            variable("stamina", int, 1, listOf(player)),
            override("tired", "stamina", int, formula("0"), during = formula("vigor < 10"), keepLonger = 5.seconds),
            asks("exhausted", "stamina == 0", "stamina"),
            vigor = 5.0,
        ).use {
            it.holds("exhausted", alex) shouldBe true
            it.vigorOfAlex(20.0)
            it.later(4.seconds)
            it.holds("exhausted", alex) shouldBe true
            it.holds("exhausted", sam) shouldBe false
            it.later(1.seconds)
            it.holds("exhausted", alex) shouldBe false

            it.vigorOfAlex(5.0)
            it.vigorOfAlex(20.0)
            it.holds("exhausted", alex) shouldBe true
            it.alexReturns()
            it.holds("exhausted", alex) shouldBe false
        }
    }

    test("Keep Longer counts nothing for a player outside the audience, also while somebody else is inside") {
        Reading(
            variable("stamina", int, 1, listOf(player)),
            audience("swamp", "vigor < 10", "weak"),
            override("weak", "stamina", int, formula("0"), during = formula("vigor > 15"), keepLonger = 30.seconds),
            asks("exhausted", "stamina == 0", "stamina"),
            vigorOfSam = 5.0,
        ).use {
            it.holds("exhausted", alex) shouldBe false
            it.vigorOfAlex(5.0)
            it.holds("exhausted", alex) shouldBe false
        }
    }

    test("under an audience an override counts for who is inside, whichever key that is") {
        val victim = Parameter("victim", Type(ProtagonistDefinition.id.use()))
        Reading(
            variable("damage", int, 10, listOf(player)),
            variable("fear", int, 1, listOf(victim, Parameter("of", Type(ProtagonistDefinition.id.use())))),
            audience("swamp", "vigor < 10", "weak", "scared"),
            override("weak", "damage", int, formula("value / 2")),
            override("scared", "fear", int, formula("9"), lines = mapOf(0 to (ProtagonistDefinition.id.use() to formula("protagonist")))),
            asks("weakened", "damage == 5", "damage"),
            asks("afraid", "fear(protagonist, protagonist) == 9", "fear"),
            vigor = 5.0,
        ).use {
            it.holds("weakened", alex) shouldBe true
            it.holds("afraid", alex) shouldBe true
            it.holds("weakened", sam) shouldBe false
            it.holds("afraid", sam) shouldBe false
            it.vigorOfAlex(20.0)
            it.holds("weakened", alex) shouldBe false
        }
    }

    test("an override whose During has no answer changes nothing") {
        Reading(
            variable("gate", text, "closed"),
            variable("zero", int, 0),
            override("failing", "gate", text, formula("\"open\""), during = formula("1 / zero > 0", "zero")),
            asks("closed", "gate == \"closed\"", "gate"),
        ).use { it.holds("closed") shouldBe true }
    }

    test("a formula can ask for what is saved, what it reads as now and what overrides make of it") {
        Reading(
            variable("gate", text, "closed"),
            variable("lever", text, "up"),
            things("Faction", listOf(Parameter("name", Type(text))), mapOf("war_points" to (int to 3))),
            override("opened", "gate", text, formula("\"open\"")),
            override("war", "Faction", int, formula("value * 2"), field = "war_points"),
            asks("one", "gate.saved == \"closed\" && gate.current == \"open\" && gate.overridden == \"open\"", "gate", "gate", "gate"),
            asks("none", "lever.saved == \"up\" && lever.current == \"up\" && lever.overridden == null", "lever", "lever", "lever"),
            asks("field", "Faction(\"Red\").war_points.saved == 3 && Faction(\"Red\").war_points.current == 6", "Faction", "Faction"),
        ).use {
            it.holds("one") shouldBe true
            it.holds("none") shouldBe true
            it.holds("field") shouldBe true
        }
    }

    /** The changes [source], which name [names], decided on [decided] after an engine with overrides ran them on [saved]. */
    suspend fun made(
        source: String,
        vararg names: String,
        saved: Map<String, Any> = emptyMap(),
        decided: Map<String, Any> = saved,
    ): DecidedChanges {
        val fixture = saidEntry("start")

        @Suppress("UNCHECKED_CAST")
        val entry = (fixture.value as EventEntry<Said>).copy(changes = Var.Computed(formula(source, *names)))
        val publication =
            FormulaPublication(
                fixture.copy(value = entry),
                variable("coins", int, 10),
                variable("result", int, 0),
                variable("luck", int, 1),
                variable("metal", text, "iron"),
                variable("factor", int, 1, listOf(Parameter("of", Type(text)))),
                definition("shop", int, Var.Computed<Int, DefinitionScope>(formula("coins * 2", "coins"))),
                definition("sale", int, Var.Computed<Int, DefinitionScope>(formula("coins + coins.current", "coins", "coins"))),
                override("rich", "coins", int, formula("1000")),
                override("lucky", "luck", int, formula("value * 2")),
                override("doubled", "factor", int, formula("2"), lines = mapOf(0 to (text to formula("\"gold\"")))),
            ).content()
        val graph = EngineGraph(Engine(EngineId("local")), emptyMap(), DemandGrace(Duration.ZERO))
        graph.publish(publication)
        val values = publication.values
        val codec = StoredCodec(values.catalog, values.bindings)

        fun row(variable: String) = variableValue(ResourceIdentity<Variable<Unit, Any>>(ResourceId(variable)), Unit).place

        fun viewOf(saved: Map<String, Any>) =
            StoredView(
                saved.entries.associate { (id, value) -> codec.wire(row(id)) to codec.encodeRow(values.execution, row(id), value) },
                emptyMap(),
                0,
                ready = true,
            )
        val variables = listOf("coins", "result", "luck", "metal", "factor")
        graph.followStored(viewOf(saved), variables.mapTo(hashSetOf()) { codec.wire(row(it)).copy(keys = emptyList()) })
        val changes = Candidate(ResourceIdentity(ResourceId("start")), entry, 0, alex, Context.EMPTY, graph.reader).changes()
        val call = codec.encode(changes)
        return DecidedChanges(
            codec.probe(call, viewOf(decided), WriteRun.first(Instant.EPOCH), values),
            waits = values.execution.canRefuse(codec.inputs(call)),
        )
    }

    /** What is stored by the changes [source] when nothing else was saved after they ran. */
    suspend fun stored(
        source: String,
        vararg names: String,
        saved: Map<String, Any> = emptyMap(),
    ): Map<String, Any?> {
        val write = made(source, *names, saved = saved).write
        write.refusal shouldBe null
        return write.changes.entries.associate { (place, value) -> (place.declaration as Declaration.Content).resource.value to value }
    }

    test("changes read what is saved, also when nothing is and in a definition they use") {
        stored("coins += 1\nresult = shop", "coins", "result", "shop") shouldBe mapOf("coins" to 11, "result" to 22)
    }

    test("changes that ask for the current value get it as it was where the entry ran") {
        stored("coins += 1\nresult = coins.current + coins", "coins", "result", "coins", "coins") shouldBe
            mapOf("coins" to 11, "result" to 1011)
        stored("result = sale", "result", "sale") shouldBe mapOf("result" to 1010)
        stored(
            "let metal = \"gold\"\nresult = 10 * factor(metal).current + factor(\"iron\").current",
            "result",
            "factor",
            "factor",
        ) shouldBe mapOf("result" to 21)
        stored("result = luck.current", "result", "luck", saved = mapOf("luck" to 5)) shouldBe mapOf("result" to 10)
    }

    test("changes that need another current value than they took along are refused, and their chain waits for that") {
        val late = made("result = factor(metal).current", "result", "factor", "metal", decided = mapOf("metal" to "gold"))
        late.write.refusal shouldBe Refused("What overrides make of factor did not come along with these changes")
        late.write.changes shouldBe emptyMap()
        late.waits shouldBe true
        made("coins += 1", "coins").waits shouldBe false
    }

    test("changes that roll read the current value of whatever they roll, every time they run") {
        repeat(20) {
            stored("result = if (chance(0.5)) luck.current else factor(\"gold\").current", "result", "luck", "factor") shouldBe
                mapOf("result" to 2)
            stored("result = factor(\"${'$'}{random(1, 1000)}\").current", "result", "factor") shouldBe mapOf("result" to 1)
        }
    }

    test("which row the current value is asked of follows what is saved and what the changes wrote before") {
        val asking = "result = factor(metal).current"
        stored(asking, "result", "factor", "metal") shouldBe mapOf("result" to 1)
        stored(asking, "result", "factor", "metal", saved = mapOf("metal" to "gold")) shouldBe mapOf("result" to 2)
        stored("metal = \"gold\"\n$asking", "result", "factor", "metal", "metal") shouldBe mapOf("metal" to "gold", "result" to 2)
    }
}
