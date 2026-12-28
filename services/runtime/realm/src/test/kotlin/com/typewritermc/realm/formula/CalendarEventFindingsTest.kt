package com.typewritermc.realm.formula

import com.typewritermc.engine.events.calendarEventEntry
import com.typewritermc.engine.events.changes
import com.typewritermc.engine.events.name
import com.typewritermc.engine.events.schedule
import com.typewritermc.engine.pages.holds
import com.typewritermc.engine.pages.keys
import com.typewritermc.engine.pages.name
import com.typewritermc.engine.pages.sequencePage
import com.typewritermc.engine.pages.staticPage
import com.typewritermc.engine.pages.variable
import com.typewritermc.formula.Formula
import com.typewritermc.formula.Var
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ProtagonistDefinition
import com.typewritermc.library.book
import com.typewritermc.library.library
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.perPlayer
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testing.routes.FixtureRounds
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.toSkir
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.kernel.v1.resource_id.ResourceId
import kotlin.time.Duration.Companion.days
import kotlin.time.Instant

/** What a creator reads about an event on a schedule while writing it. */
val CalendarEventFindingsTest by testSuite {
    test("changes on a schedule read their moment and what everyone shares, and no player") {
        val events =
            mapOf(
                "fair" to "opened = scheduled + 1.days",
                "gift" to "coins += 1",
            )
        val entries = linkedMapOf<String, ResourceId>()
        val page =
            setup("calendar-player") {
                library {
                    books.book("market") {
                        pages.staticPage("stock") {
                            elements.variable<Unit, Instant>("opened", ScalarKind.UNIT.use, ScalarKind.TIMESTAMP.use) {
                                this.name("opened")
                                holds(oneValue(ScalarKind.TIMESTAMP.use, Var.Value(Instant.fromEpochSeconds(0))))
                            }
                            elements.variable<Protagonist, Int>("coins", ProtagonistDefinition.id.use(), intUse) {
                                keys(perPlayer)
                                this.name("coins")
                                holds(oneValue(intUse, Var.Value(0)))
                            }
                        }
                        pages.sequencePage("events") {
                            for ((key, source) in events) {
                                entries[key] =
                                    elements
                                        .calendarEventEntry(key) {
                                            this.name(key)
                                            schedule(FixtureRounds(7.days))
                                            changes(Var.Computed(Formula(source)))
                                        }.id
                                        .toSkir()
                            }
                        }
                    }
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) {
            settle()
            entries.mapValues { (_, entry) -> errorsOn(entry).map { it.code to it.message } } shouldBe
                mapOf(
                    "fair" to emptyList(),
                    "gift" to
                        listOf(
                            "formula_context_unfillable" to
                                "`coins` needs a `protagonist`, and nothing here gives one. " +
                                "Write whose it is, as in `someone.coins`",
                        ),
                )
        }
    }
}
