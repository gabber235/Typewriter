package com.typewritermc.realm.formula

import com.typewritermc.engine.audiences.criterion
import com.typewritermc.engine.audiences.formulaAudienceEntry
import com.typewritermc.engine.audiences.name
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.condition
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.variableEventEntry
import com.typewritermc.engine.pages.default
import com.typewritermc.engine.pages.manifestPage
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId

/** An event that follows [variable]. */
private class Following(
    val variable: String,
    val changes: String? = null,
    val condition: String? = "true",
)

/** The problems of each of [events], among the variables `kills` and `trophies` of each player and the shared `everyone` and `rounds`. */
private suspend fun problemsOf(
    name: String,
    vararg events: Pair<String, Following>,
): Map<String, List<Pair<String, String>>> {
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
                                        this.name(name)
                                        default(Var.Value(0))
                                    }
                                }
                            val shared =
                                listOf("everyone", "rounds").associateWith { name ->
                                    elements.variable<Unit, Int>(name, ScalarKind.UNIT.use, intUse) {
                                        this.name(name)
                                        default(Var.Value(0))
                                    }
                                }
                            val streak =
                                elements.variable<Session, Int>("streak", SessionDefinition.id.use(), intUse) {
                                    this.name("streak")
                                    default(Var.Value(0))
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
                        for ((key, following) in events) {
                            entries[key] =
                                elements
                                    .variableEventEntry<Int>(key, intUse) {
                                        this.name(key)
                                        variable = variables.getValue(following.variable)
                                        following.condition?.let { condition(Var.Computed(Formula(it))) }
                                        following.changes?.let { changes(Var.Computed(Formula(it))) }
                                    }.id
                                    .toSkir()
                        }
                    }
                }
            }
        }
    val found = linkedMapOf<String, List<Pair<String, String>>>()
    withSetup(page, catalog = routeFixtureCatalog) {
        settle()
        entries.forEach { (key, entry) -> found[key] = errorsOn(entry).map { it.code to it.message } }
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
}
