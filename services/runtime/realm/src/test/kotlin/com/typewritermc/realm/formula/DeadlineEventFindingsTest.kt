package com.typewritermc.realm.formula

import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.deadline
import com.typewritermc.engine.events.deadlineEventEntry
import com.typewritermc.engine.events.name
import com.typewritermc.engine.pages.default
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.events.StoredVariable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.identity.Session
import com.typewritermc.identity.SessionDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.FormulaPageBuilder
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.setup.setup
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Instant

/** The problems of an event for each of [events], which gives its variable, its deadline and its changes. */
private suspend fun problemsOf(
    name: String,
    vararg events: Pair<String, Triple<String, String, String>>,
): Map<String, List<Pair<String, String>>> {
    val entries = linkedMapOf<String, ResourceId>()
    val moment = ScalarKind.TIMESTAMP.use
    val page =
        setup(name) {
            library {
                books.book("smithy") {
                    val variables = linkedMapOf<String, SetupHandle<StoredVariable>>()
                    pages.staticPage("stock") {
                        val start = Var.Value<Instant, com.typewritermc.formula.DefinitionScope>(Instant.fromEpochSeconds(0))
                        FormulaPageBuilder(elements).formula("soon", moment, "now + 1.minutes")
                        variables["ready"] =
                            elements.variable<Protagonist, Instant>("ready", ProtagonistDefinition.id.use(), moment) {
                                this.name("ready")
                                default(start)
                            }
                        variables["fair"] =
                            elements.variable<Unit, Instant>("fair", ScalarKind.UNIT.use, moment) {
                                this.name("fair")
                                default(start)
                            }
                        variables["visit"] =
                            elements.variable<Session, Instant>("visit", SessionDefinition.id.use(), moment) {
                                this.name("visit")
                                default(start)
                            }
                        elements.variable<Protagonist, Int>("finished", ProtagonistDefinition.id.use(), intUse) {
                            this.name("finished")
                            default(Var.Value(0))
                        }
                    }
                    pages.sequencePage("events") {
                        for ((key, event) in events) {
                            val (variable, deadline, changes) = event
                            entries[key] =
                                elements
                                    .deadlineEventEntry<Instant>(key, moment) {
                                        this.name(key)
                                        this.variable = variables.getValue(variable)
                                        deadline(Var.Computed(Formula(deadline)))
                                        changes(Var.Computed(Formula(changes)))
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

/** What a creator reads about an event that waits for a moment in a variable while writing it. */
val DeadlineEventFindingsTest by testSuite {
    test("a deadline reads the value it belongs to and nothing that moves by itself, while its changes may") {
        fun more(what: String) = listOf("deadline_reads_more" to "A deadline can only read `value`, not $what.")
        problemsOf(
            "deadline-reads",
            "fine" to Triple("ready", "value + 10.minutes", "finished += 1\nready = now + 1.hours"),
            "clock" to Triple("ready", "now + 10.minutes", "finished += 1"),
            "hidden" to Triple("ready", "soon", "finished += 1"),
            "other" to Triple("ready", "if (fair < value) value else null", "finished += 1"),
        ) shouldBe
            mapOf(
                "fine" to emptyList(),
                "clock" to more("the clock"),
                "hidden" to more("the clock"),
                "other" to more("the variable `fair`"),
            )
    }

    test("an event waits for each player or for everyone, who has no player to change values of") {
        val shared = "Everyone shares `fair`, so its event has no player whose values this could use."
        problemsOf(
            "deadline-keys",
            "opening" to Triple("fair", "value", "fair = now + 1.days"),
            "gift" to Triple("fair", "value", "finished += 1"),
            "leaving" to Triple("visit", "value", "fair = now"),
        ) shouldBe
            mapOf(
                "opening" to emptyList(),
                "gift" to listOf("variable_event_without_player" to shared),
                "leaving" to
                    listOf("variable_event_key" to "An event can only follow a variable kept for each player or shared by everyone."),
            )
    }
}
