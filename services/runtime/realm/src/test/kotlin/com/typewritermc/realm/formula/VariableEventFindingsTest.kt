package com.typewritermc.realm.formula

import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.linkTo
import com.typewritermc.engine.events.name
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
import com.typewritermc.realm.testing.warningsOn
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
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
)

/** What [variable] is kept for. */
private fun keyOf(variable: String): TypeUse =
    when (variable) {
        "streak" -> SessionDefinition.id.use()
        "everyone", "rounds" -> ScalarKind.UNIT.use
        else -> ProtagonistDefinition.id.use()
    }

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
                            held + shared + ("streak" to streak)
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
                            entries[key] =
                                elements
                                    .variableEventEntry<Any, Int>(key, keyOf(following.variable), intUse) {
                                        this.name(key)
                                        variable = variables.getValue(following.variable)
                                        following.condition?.let { condition(Var.Computed(Formula(it))) }
                                        following.server?.let { server(Engine(EngineId(it))) }
                                        if (following.greets) triggers(listOf(linkTo(greet)))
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

    test("an event of what everyone shares cannot need a player") {
        val missing =
            listOf(
                "variable_event_without_player" to
                    "Everyone shares `everyone`, so its event has no player whose values this could use.",
            )
        problemsOf(
            "event-shared",
            "writes" to Following("everyone", "trophies += 1"),
            "reads" to Following("everyone", condition = "kills > 3"),
            "asks" to Following("everyone", condition = "protagonist == protagonist"),
        ) shouldBe mapOf("writes" to missing, "reads" to missing, "asks" to missing)
    }

    test("a condition cannot read a live value, which the realm running the event does not have") {
        problemsOf("event-live", "crowded" to Following("kills", condition = "guests.members.size > 3")) shouldBe
            mapOf("crowded" to listOf("variable_event_live" to "The realm runs this event, so its condition cannot read a live value."))
    }

    test("an event cannot follow what is kept for something other than a player") {
        val refused = listOf("variable_event_key" to "An event can only follow a variable kept for each player or shared by everyone.")
        problemsOf(
            "event-session",
            "tick" to Following("streak"),
            "untouched" to Following("streak", condition = null),
        ) shouldBe mapOf("tick" to refused, "untouched" to refused)
    }

    test("the links of what everyone shares need a server the realm has, and those of a player do not") {
        val gone = listOf("This realm no longer has the chosen server, so the links never run. Choose another one, or leave it empty.")
        warningsOf(
            "event-server",
            "any" to Following("everyone"),
            "listed" to Following("everyone", server = "lobby"),
            "gone" to Following("everyone", server = "arena"),
            "player" to Following("kills", server = "arena"),
        ) shouldBe mapOf("any" to emptyList(), "listed" to emptyList(), "gone" to gone, "player" to emptyList())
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
