package com.typewritermc.realm.formula

import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.OneValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.SetupField
import com.typewritermc.testkit.setup.fields
import com.typewritermc.testkit.setup.oneValue
import com.typewritermc.types.nullable
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent

/** What a creator reads about the fields of a variable while writing them. */
val HoldsFindingsTest by testSuite {
    test("a field needs a name that no other field and no key has") {
        val number = { name: String, id: String -> SetupField(name, intUse, Var.Value(0), id) }
        val page =
            setup("fields-named") {
                formulaPage {
                    holding("fine", fields(number("bank", "a"), number("kills", "b")), keyed("name" to textUse))
                    holding("empty", fields(), keyed("name" to textUse))
                    holding("nameless", fields(number("", "a")), keyed("name" to textUse))
                    holding("twice", fields(number("bank", "a"), number("bank", "b")), keyed("name" to textUse))
                    holding("asKey", fields(number("name", "a")), keyed("name" to textUse))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("fine", "empty")) errorsOn(demo.named(name)).shouldBeEmpty()
            listOf("nameless", "twice", "asKey").associateWith { name -> errorsOn(demo.named(name)).map { it.code to it.message } } shouldBe
                mapOf(
                    "nameless" to listOf("field_name" to "A field needs a name."),
                    "twice" to listOf("field_name" to "Another field is already called `bank`."),
                    "asKey" to listOf("field_name" to "A key of this variable is already called `name`."),
                )
        }
    }

    test("a type that names a variable needs that variable to hold fields") {
        val page =
            setup("fields-types") {
                formulaPage {
                    val club = holding("Club", fields(), keyed("name" to textUse))
                    val coins = holding("coins", fields(), keyed("name" to textUse))
                    val types =
                        listOf(
                            "member" to thingType(club),
                            "saver" to thingType(coins),
                            "lost" to ThingDefinition.id.use(listOf(intUse)),
                        )
                    for ((name, thing) in types) {
                        val type = thing.nullable()
                        holding(name, oneValue(type, Var.Value(null)))
                        holding("${name}Field", fields(SetupField("of", type, Var.Value(null))))
                    }
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("member", "memberField", "saver", "saverField")) errorsOn(demo.named(name)).shouldBeEmpty()

            val number = encoder.encode(OneValueDefinition.id.use(listOf(intUse)), OneValue(Var.Value(0)))
            commit(EditIntent.createSetValue(at = VariableFields.holds.path.on(demo.named("coins")), value = number)).shouldBeCommitted()
            settle()
            for (name in listOf("member", "memberField")) errorsOn(demo.named(name)).shouldBeEmpty()
            for ((name, message) in listOf(
                "saver" to "`coins` holds one value, so its name is no type.",
                "lost" to "This is a thing of no variable, so nothing can be stored here.",
            )) {
                for (place in listOf(name, "${name}Field")) {
                    errorsOn(demo.named(place)).map { it.code to it.message } shouldBe listOf("held_type" to message)
                }
            }
        }
    }
}
