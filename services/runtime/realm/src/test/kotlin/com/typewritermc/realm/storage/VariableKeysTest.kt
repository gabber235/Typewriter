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
import com.typewritermc.engine.pages.default
import com.typewritermc.engine.pages.definition
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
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
import com.typewritermc.stored.StoredCodec
import com.typewritermc.stored.WriteRun
import com.typewritermc.testing.routes.FixtureHappening
import com.typewritermc.testing.routes.FixtureHappeningDefinition
import com.typewritermc.testing.routes.fixtureStaticEntry
import com.typewritermc.testing.routes.name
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

private val ALICE = Protagonist(PrincipalId("minecraft", "alice"))
private val BOB = Protagonist(PrincipalId("minecraft", "bob"))
private val player = ProtagonistDefinition.id.use()

/** A published page of whole number variables, each with its keys, and of changes to them, each called by its name. */
private class Kept(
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

private suspend fun keeping(
    name: String,
    variables: Map<String, List<Parameter>>,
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
                            for ((key, type, kept) in listOf(
                                Triple("feeling", mood.use, emptyList()),
                                Triple(
                                    "days",
                                    intUse,
                                    keyed("mood" to mood.use),
                                ),
                            )) {
                                named[key] =
                                    elements
                                        .variable<Any, Any>(key, ScalarKind.UNIT.use, type) {
                                            this.name(key)
                                            keys(kept)
                                            default(if (type == intUse) Var.Value(0) else Var.Computed(Formula("Calm")))
                                        }.id
                                        .toSkir()
                            }
                        }
                        for ((key, kept) in variables) {
                            named[key] =
                                elements
                                    .variable<Any, Int>(key, ScalarKind.UNIT.use, intUse) {
                                        this.name(key)
                                        keys(kept)
                                        default(Var.Value(0))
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

/** Texts a player could give that are easily taken for one another. The last two look the same. */
private val ODD_TEXTS =
    listOf(
        "",
        " ",
        "red",
        "Red",
        "RED",
        "red ",
        "\"red\"",
        "red\\",
        "'red'",
        "a|b",
        "a:b",
        "[]",
        "null",
        "\u0000",
        "\n",
        "🐲",
        "é",
        "e\u0301",
    ) +
        listOf("x", "y").map { "n".repeat(255) + it }

/** [text] as a formula writes it, with every character spelled out. */
private fun quoted(text: String) = text.map { "\\u" + it.code.toString(16).padStart(4, '0') }.joinToString("", "\"", "\"")

private val KEYS = ValuePath.root.field("keys")

/** The keys of the variable [resource] as saved, each with the id it keeps. */
private fun RealmFixture.keysOf(resource: ResourceId): List<ListItem> =
    (record(resource).valueAt(KEYS)?.unwrapNamed() as DataValue.ListValueWrapper).value.items

/** Gives the key at [index] of the variable [resource] the name [name]. */
private fun RealmFixture.renameKey(
    resource: ResourceId,
    index: Int,
    name: String,
): EditIntent =
    EditIntent.createSetValue(
        at = ValueLocation.of(resource, KEYS.item(keysOf(resource)[index].id).field("name")),
        value = DataValue.StringValueWrapper(name),
    )

/** What is stored for each set of keys of a variable, whichever way a formula or Kotlin names it. */
val VariableKeysTest by testSuite {
    test("a call, a dot and a name alone find the same row, also of several keys and of keys that own nothing") {
        val variables =
            mapOf(
                "kills" to keyed("protagonist" to player),
                "founded" to keyed("name" to textUse),
                "rank" to keyed("clan" to textUse, "protagonist" to player),
                "slot" to keyed("number" to intUse),
                "seen" to emptyList(),
            )
        val acts =
            mapOf(
                "fill" to
                    "kills(protagonist) += 1\nprotagonist.kills += 1\nkills += 1\nfounded(\"Red\") = 5\n\"Red\".founded += 1\nslot(3) = 8",
                "rise" to
                    "rank(\"Red\", protagonist) = 2\n\"Red\".rank += 3\nrank(\"Blue\") = 9\nseen = rank(\"Red\") * 100 + rank(\"Blue\")",
                "other" to "seen = slot(4) + founded(\"red\")",
            )
        keeping("keys-row", variables, acts) { kept ->
            kept.act("fill") shouldBe Committed
            kept.held("kills", ALICE) shouldBe 3
            kept.held("founded", "Red") shouldBe 6
            kept.act("rise") shouldBe Committed
            kept.held("seen") shouldBe 509
            kept.act("other") shouldBe Committed
            kept.held("seen") shouldBe 0
        }
    }

    test("two different texts are never the same row, and each finds its own again") {
        val source = ODD_TEXTS.withIndex().joinToString("\n") { (index, text) -> "founded(${quoted(text)}) = ${index + 1}" }
        keeping("keys-text", mapOf("founded" to keyed("name" to textUse)), mapOf("found" to source)) { kept ->
            kept.act("found") shouldBe Committed
            ODD_TEXTS.map { kept.held("founded", it) } shouldBe ODD_TEXTS.indices.map { it + 1 }
        }
    }

    test("a text that cannot be told apart as a key is refused in words, and stores nothing") {
        val refused =
            mapOf(
                "long" to ("n".repeat(257) to "A text of more than 256 characters cannot be a key."),
                "broken" to ("\uD83D" to "This text holds half a character, so it cannot be a key."),
            )
        val acts = refused.mapValues { (_, text) -> "seen = 1\nfounded(${quoted(text.first)}) = 1" }
        keeping("keys-refused", mapOf("founded" to keyed("name" to textUse), "seen" to emptyList()), acts) { kept ->
            for ((act, text) in refused) (kept.act(act) as Refused).message.orEmpty() shouldContain text.second
            kept.held("seen") shouldBe null
        }
    }

    test("a renamed variable and a renamed key keep what is stored") {
        val variables =
            mapOf(
                "kills" to keyed("protagonist" to player),
                "rank" to keyed("clan" to textUse, "member" to player),
                "seen" to emptyList(),
            )
        val acts =
            mapOf(
                "fill" to "kills = 7\nrank(\"Red\", protagonist) = 2",
                "look" to "seen = rank(\"Red\", protagonist) * 10 + kills(protagonist)",
            )
        keeping("keys-renamed", variables, acts) { kept ->
            kept.act("fill") shouldBe Committed
            commit(rename(kept.named("kills"), "slain"), rename(kept.named("rank"), "title")).shouldBeCommitted()
            commit(renameKey(kept.named("kills"), 0, "hunter"), renameKey(kept.named("rank"), 0, "guild")).shouldBeCommitted()
            settle()
            kept.publish()
            kept.held("kills", ALICE) shouldBe 7
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 27
        }
    }

    test("a reset of a player ends the rows that have them as one of their keys, and no others") {
        val variables =
            mapOf(
                "founded" to keyed("name" to textUse),
                "rank" to keyed("clan" to textUse, "member" to player),
                "seen" to emptyList(),
            )
        val acts =
            mapOf(
                "join" to "founded(\"Red\") = 5\nrank(\"Red\", protagonist) = 2",
                "look" to "seen = 10 + rank(\"Red\", protagonist)",
            )
        keeping("keys-reset", variables, acts) { kept ->
            for (who in listOf(ALICE, BOB)) kept.act("join", who) shouldBe Committed
            kept.reset(ALICE)
            kept.act("look", ALICE) shouldBe Committed
            kept.held("seen") shouldBe 10
            kept.act("look", BOB) shouldBe Committed
            kept.held("seen") shouldBe 12
            kept.held("founded", "Red") shouldBe 5
        }
    }

    test("an entry is a key that finds its row again after a new publication, also by a new name") {
        val variables = mapOf("mood" to keyed("npc" to entryRef, "protagonist" to player), "seen" to emptyList())
        val acts =
            mapOf(
                "cheer" to "smith.mood = 3\nbaker.mood = 4",
                "look" to "seen = mood(smith, protagonist) * 10 + baker.mood",
            )
        keeping("keys-entry", variables, acts, entries = listOf("smith", "baker")) { kept ->
            kept.act("cheer") shouldBe Committed
            commit(rename(kept.named("smith"), "blacksmith")).shouldBeCommitted()
            settle()
            kept.publish()
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 34
        }
    }

    test("rows stay when keys change places, and are found again when an added or a removed key is undone") {
        val both = "(clan = \"Red\", season = 1)"
        val alone = "(clan = \"Red\")"
        val variables =
            mapOf(
                "rank" to keyed("clan" to textUse, "season" to intUse),
                "founded" to keyed("clan" to textUse),
                "seen" to emptyList(),
            )
        val acts =
            mapOf(
                "fill" to "rank$both = 2\nfounded$alone = 5",
                "rankOfBoth" to "seen = 10 + rank$both",
                "rankAlone" to "seen = 10 + rank$alone",
                "foundedByBoth" to "seen = 10 + founded$both",
                "foundedAlone" to "seen = 10 + founded$alone",
            )
        keeping("keys-changed", variables, acts) { kept ->
            val rank = ValueLocation.of(kept.named("rank"), KEYS)
            val founded = ValueLocation.of(kept.named("founded"), KEYS)
            val (clan, season) = keysOf(rank.resource)
            val again = season.copy(id = ItemId(value = "again"))

            suspend fun after(
                edit: EditIntent,
                act: String,
            ): Any? {
                commit(edit).shouldBeCommitted()
                settle()
                kept.publish()
                kept.act(act) shouldBe Committed
                return kept.held("seen")
            }
            kept.act("fill") shouldBe Committed
            after(EditIntent.createMove(at = rank, item = clan.id, after = season.id), "rankOfBoth") shouldBe 12

            after(EditIntent.createRemove(at = rank, item = season.id), "rankAlone") shouldBe 10
            after(EditIntent.createInsert(at = rank, after = clan.id, item = season), "rankOfBoth") shouldBe 12

            after(EditIntent.createInsert(at = founded, after = null, item = again), "foundedByBoth") shouldBe 10
            after(EditIntent.createRemove(at = founded, item = again.id), "foundedAlone") shouldBe 15

            // One of several keys that is made anew is another key, although it looks the same.
            after(EditIntent.createRemove(at = rank, item = season.id), "rankAlone") shouldBe 10
            after(EditIntent.createInsert(at = rank, after = clan.id, item = again), "rankOfBoth") shouldBe 10
        }
    }

    test("a renamed choice keeps what is stored, as a value and as a key") {
        val acts =
            mapOf(
                "cheer" to "feeling = Merry\ndays(Merry) += 3",
                "look" to "seen = if (feeling == Glad) days(Glad) else 0",
            )

        fun moods(second: String) =
            declares {
                union("mood") {
                    case("k1", called = "Calm")
                    case("k2", called = second)
                }
            }
        keeping("keys-choice", mapOf("seen" to emptyList()), acts, moods("Merry")) { kept ->
            kept.act("cheer") shouldBe Committed
            commit(setTypes(kept.named("mood"), moods("Glad"))).shouldBeCommitted()
            settle()
            kept.publish()
            kept.act("look") shouldBe Committed
            kept.held("seen") shouldBe 3
        }
    }
}
