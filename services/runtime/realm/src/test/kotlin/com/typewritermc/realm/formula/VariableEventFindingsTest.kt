package com.typewritermc.realm.formula

import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.runsWhen
import com.typewritermc.engine.events.server
import com.typewritermc.engine.events.triggers
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.RunsWhen
import com.typewritermc.extensions.basic.entries.sequence.actions.name
import com.typewritermc.extensions.basic.entries.sequence.actions.simpleMessageActionEntry
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.loader.api.GameServer
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.serve
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.catalog.derived
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.kernel.v1.resource_id.ResourceId

/** An event that follows [variable]. */
private class Following(
    val variable: String,
    val changes: String? = null,
    val condition: String? = "true",
    /** The server its links run on. */
    val server: String? = null,
    /** Whether its links lead to `greet`, which tells a player something. */
    val greets: Boolean = false,
    /** The condition of an entry behind it, whose findings go by `after` and the name of the event. */
    val after: String? = null,
    val runsWhen: RunsWhen = RunsWhen.ReadsDifferently,
)

/** What this variable holds, as its own content says. */
private fun SetupHandle<*>.valueType(): TypeUse = TypeDefinitionId.derived(id.toSkir(), "T").use()

/** What a creator reads about [events] while the realm has the server `lobby`. */
private suspend fun warningsOf(
    name: String,
    vararg events: Pair<String, Following>,
) = findingsOf(name, *events) { entry ->
    serve(listOf(GameServer("lobby", connected = false)), emptyMap())
    warningsOn(entry)
}

private suspend fun problemsOf(
    name: String,
    vararg events: Pair<String, Following>,
) = findingsOf(name, *events) { entry -> errorsOn(entry).map { it.code to it.message } }

/**
 * What [find] reads of each of [events], among the variables `kills` and `trophies` of each player and the shared
 * `everyone` and `rounds`.
 */
private suspend fun <T> findingsOf(
    name: String,
    vararg events: Pair<String, Following>,
    find: suspend RealmFixture.(ResourceId) -> T,
): Map<String, T> {
    val entries = linkedMapOf<String, ResourceId>()
    val page =
        setup(name) {
            library {
                books.book("hunt") {
                    val variables =
                        pages.staticPage("score") {
                            val held =
                                listOf("kills", "trophies").associateWith { name ->
                                    elements.variable<Protagonist, Int>(name, ProtagonistDefinition.id.use(), intUse) {
                                        keys(perPlayer)
                                        this.name(name)
                                        holds(oneValue(intUse, Var.Value(0)))
                                    }
                                }
                            val shared =
                                listOf("everyone", "rounds").associateWith { name ->
                                    elements.variable<Unit, Int>(name, ScalarKind.UNIT.use, intUse) {
                                        this.name(name)
                                        holds(oneValue(intUse, Var.Value(0)))
                                    }
                                }
                            val streak =
                                elements.variable<Session, Int>("streak", SessionDefinition.id.use(), intUse) {
                                    keys(keyed("session" to SessionDefinition.id.use()))
                                    this.name("streak")
                                    holds(oneValue(intUse, Var.Value(0)))
                                }
                            val guild =
                                elements.variable<Any, Any>("Guild", ScalarKind.UNIT.use, ScalarKind.UNIT.use) {
                                    keys(keyed("name" to textUse))
                                    this.name("Guild")
                                    holds(fields(SetupField("kills", intUse, Var.Value(0)), SetupField("bank", intUse, Var.Value(0))))
                                }
                            val debt =
                                elements.variable<Any, Int>("debt", ScalarKind.UNIT.use, intUse) {
                                    keys(keyed("from" to player, "to" to player))
                                    this.name("debt")
                                    holds(oneValue(intUse, Var.Value(0)))
                                }
                            held + shared + ("streak" to streak) + ("Guild" to guild) + ("debt" to debt)
                        }
                    pages.manifestPage("audiences") {
                        elements.formulaAudienceEntry("guests") {
                            this.name("guests")
                            criterion(Var.Value(true))
                        }
                    }
                    pages.sequencePage("events") {
                        val greet = elements.simpleMessageActionEntry("greet") { this.name("greet") }
                        for ((key, following) in events) {
                            val followed = variables.getValue(following.variable)
                            val after = following.after?.let { elements.step("after $key", condition = reading(it)) }
                            after?.let { entries["after $key"] = it.id.toSkir() }
                            entries[key] =
                                elements
                                    .variableEventEntry<Any, Any>(key, ScalarKind.UNIT.use, followed.valueType()) {
                                        this.name(key)
                                        variable = followed
                                        runsWhen(following.runsWhen)
                                        following.condition?.let { condition(Var.Computed(Formula(it))) }
                                        following.server?.let { server(Engine(EngineId(it))) }
                                        triggers(listOfNotNull(greet.takeIf { following.greets }, after).map { linkTo(it) })
                                        following.changes?.let { changes(Var.Computed(Formula(it))) }
                                    }.id
                                    .toSkir()
                        }
                    }
                }
            }
        }
    val found = linkedMapOf<String, T>()
    withSetup(page, catalog = chainCatalog) {
        settle()
        entries.forEach { (key, entry) -> found[key] = find(entry) }
    }
    return found
}

/** What a creator reads about an event that follows a variable while writing it. */
val VariableEventFindingsTest by testSuite {
    test("an event writes other variables, the shared ones of its player's event too") {
        problemsOf(
            "event-fine",
            "praise" to Following("kills", "trophies += 1\neveryone += value", "value > previous and protagonist == protagonist"),
            "count" to Following("everyone", "rounds += value - previous"),
        ) shouldBe mapOf("praise" to emptyList(), "count" to emptyList())
    }

    test("changes that lead back to the variable they follow are found at every event of the round") {
        fun back(name: String) =
            listOf("variable_event_cycle" to "These changes lead back to `$name`, so they would start this event again without end.")
        problemsOf(
            "event-cycle",
            "self" to Following("kills", "kills -= 1", "value > 100"),
            "there" to Following("trophies", "everyone += 1"),
            "back" to Following("everyone", "rounds += 1"),
        ) shouldBe mapOf("self" to back("kills"), "there" to emptyList(), "back" to emptyList())
        problemsOf(
            "event-round",
            "into" to Following("kills", "everyone += 1"),
            "there" to Following("everyone", "if (value > 3) { rounds += 1 }"),
            "back" to Following("rounds", "everyone -= 1"),
        ) shouldBe mapOf("into" to emptyList(), "there" to back("everyone"), "back" to back("rounds"))
    }

    test("a save cannot start an event that waits for an override, so such an event may change what it follows") {
        problemsOf(
            "event-override-cycle",
            "begins" to Following("kills", "kills += 1", runsWhen = RunsWhen.OverrideBegins()),
            "ends" to Following("trophies", "trophies += 1", runsWhen = RunsWhen.OverrideEnds()),
        ) shouldBe mapOf("begins" to emptyList(), "ends" to emptyList())
    }

    test("an event of what everyone shares cannot need a player") {
        fun missing(name: String) =
            listOf(
                "formula_context_unfillable" to
                    "`$name` needs a `protagonist`, and nothing here gives one. Write whose it is, as in `someone.$name`",
            )
        problemsOf(
            "event-shared",
            "writes" to Following("everyone", "trophies += 1"),
            "reads" to Following("everyone", condition = "kills > 3"),
        ) shouldBe mapOf("writes" to missing("trophies"), "reads" to missing("kills"))
    }

    test("changes of a thing lead back only through a field that the condition of an event reads") {
        val back = listOf("variable_event_cycle" to "These changes lead back to `Guild`, so they would start this event again without end.")
        problemsOf(
            "event-fields",
            "hundred" to Following("Guild", "value.bank += 500", "previous.kills < 100 and value.kills >= 100"),
            "rich" to Following("Guild", "value.bank -= 1", "value.bank > 100"),
        ) shouldBe mapOf("hundred" to emptyList(), "rich" to back)
        problemsOf("event-every-field", "any" to Following("Guild", "value.bank += 1", condition = null)) shouldBe mapOf("any" to back)
    }

    test("a condition cannot read a live value, which the realm running the event does not have") {
        val live = listOf("variable_event_live" to "The realm runs this event, so its condition cannot read a live value.")
        problemsOf(
            "event-live",
            "crowded" to Following("kills", condition = "guests.members.size > 3"),
            "misty" to Following("kills", condition = "mist > 3"),
        ) shouldBe mapOf("crowded" to live, "misty" to live)
    }

    test("an event reads what its variable is kept for by the name of that key") {
        problemsOf("event-session", "tick" to Following("streak", "everyone += streak(session)")) shouldBe mapOf("tick" to emptyList())
    }

    test("the links of an event that is for no player need a server the realm has, and those of a player do not") {
        val gone = listOf("This realm no longer has the chosen server, so the links never run. Choose another one, or leave it empty.")
        warningsOf(
            "event-server",
            "any" to Following("everyone"),
            "listed" to Following("everyone", server = "lobby"),
            "gone" to Following("everyone", server = "arena"),
            "session" to Following("streak", server = "arena"),
            "player" to Following("kills", server = "arena"),
        ) shouldBe
            mapOf("any" to emptyList(), "listed" to emptyList(), "gone" to gone, "session" to gone, "player" to emptyList())
    }

    test("an entry behind an event reads the keys, the value and the previous value by name") {
        problemsOf(
            "event-behind",
            "owe" to Following("debt", after = "from == to and value > previous"),
            "score" to Following("Guild", after = "name != \"\" and value.bank > previous.kills"),
            "nobody" to Following("debt", after = "protagonist == from"),
        ).filterKeys { it.startsWith("after") } shouldBe
            mapOf(
                "after owe" to emptyList(),
                "after score" to emptyList(),
                "after nobody" to listOf("formula_unknown_name" to "`protagonist` is unknown"),
            )
    }

    test("the links give the player a variable is kept for, and none for what everyone shares") {
        problemsOf(
            "event-player",
            "player" to Following("kills", greets = true),
            "everyone" to Following("everyone", greets = true),
        ) shouldBe
            mapOf(
                "player" to emptyList(),
                "everyone" to
                    listOf("link_input_missing" to "`greet` needs `protagonist` (record), which this link does not fill in."),
            )
    }
}
