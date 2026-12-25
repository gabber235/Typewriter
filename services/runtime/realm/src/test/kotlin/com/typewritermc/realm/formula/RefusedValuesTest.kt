package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.plainValueLocation
import com.typewritermc.realm.testing.publicationBlockers
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.time.Date
import com.typewritermc.time.DateDefinition
import com.typewritermc.time.TimeZone
import com.typewritermc.time.TimeZoneDefinition
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.DataValue

/** A value its own Kotlin type refuses is found where a creator typed it, before anything reads it. */
val RefusedValuesTest by testSuite {
    test("a stored zone nobody knows and a day that does not exist each have one finding at that value, until it is corrected") {
        val page =
            setup("refused-values") {
                formulaPage {
                    definition("zone", TimeZoneDefinition.id.use(), TimeZone.UTC)
                    definition("deadline", DateDefinition.id.use(), Date(2026, 2, 28))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("zone")).shouldBeEmpty()
            errorsOn(demo.named("deadline")).shouldBeEmpty()

            val zone = plainValueLocation(demo.named("zone"))
            val deadline = plainValueLocation(demo.named("deadline"))
            commit(
                EditIntent.createSetValue(at = zone.field("id"), value = DataValue.StringValueWrapper("Europe/Atlantis")),
            ).shouldBeCommitted()
            commit(EditIntent.createSetValue(at = deadline.field("day"), value = encoder.encode(intUse, 29))).shouldBeCommitted()
            settle()

            errorsOn(demo.named("zone")).map { it.code to it.message } shouldBe
                listOf("value_refused" to "There is no time zone Europe/Atlantis.")
            errorsOn(demo.named("deadline")).map { it.code to it.message } shouldBe
                listOf("value_refused" to "There is no day 29 of month 2 in the year 2026.")
            publicationBlockers().filter { it.primary?.resource == demo.named("zone") }.map { it.message } shouldBe
                listOf("There is no time zone Europe/Atlantis.")

            commit(EditIntent.createSetValue(at = deadline.field("day"), value = encoder.encode(intUse, 28))).shouldBeCommitted()
            settle()
            errorsOn(demo.named("deadline")).shouldBeEmpty()
            errorsOn(demo.named("zone")).map { it.code } shouldBe listOf("value_refused")
        }
    }

    test("a fixed value that is refused has a finding while it is written, wherever the formula stands") {
        val page =
            setup("refused-zone-formula") {
                formulaPage {
                    formula("evening", booleanUse, "now.hour(TimeZone(\"Europe/Atlantis\")) >= 20")
                    formula("impossible", booleanUse, "today == Date(2026, 2, 30)")
                    formula("body", functionUse(result = booleanUse), "today == Date(2026, 2, 30)")
                    formula("late", booleanUse, "now.hour(TimeZone(\"Europe/Amsterdam\")) >= 20")
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("evening")).map { it.code to it.message } shouldBe
                listOf("formula_failed" to "This formula failed: There is no time zone Europe/Atlantis.")
            listOf("impossible", "body").forEach { name ->
                errorsOn(demo.named(name)).map { it.message } shouldBe
                    listOf("This formula failed: There is no day 30 of month 2 in the year 2026.")
            }
            errorsOn(demo.named("late")).shouldBeEmpty()
        }
    }
}
