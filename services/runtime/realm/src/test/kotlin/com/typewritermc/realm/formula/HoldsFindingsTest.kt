package com.typewritermc.realm.formula

import com.typewritermc.engine.pages.VariableFields
import com.typewritermc.formula.OneValue
import com.typewritermc.formula.OneValueDefinition
import com.typewritermc.formula.Var
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.computed
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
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
                    holding("asWord", fields(number("saved", "a")), keyed("name" to textUse))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("fine", "empty")) errorsOn(demo.named(name)).shouldBeEmpty()
            listOf("nameless", "twice", "asKey", "asWord").associateWith { name ->
                errorsOn(demo.named(name)).map { it.code to it.message }
            } shouldBe
                mapOf(
                    "nameless" to listOf("field_name" to "A field needs a name."),
                    "twice" to listOf("field_name" to "Another field is already called `bank`."),
                    "asKey" to listOf("field_name" to "A key of this variable is already called `name`."),
                    "asWord" to
                        listOf(
                            "field_name" to
                                "`saved` right behind a variable says which value of it you want, so no field can be called that.",
                        ),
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

    test("what points to a thing can be empty, because that thing can be dropped") {
        val page =
            setup("fields-empty") {
                formulaPage {
                    val club = thingType(holding("Club", fields(), keyed("name" to textUse)))
                    val named = keyed("name" to textUse)
                    holding("firm", fields(SetupField("of", club, computed("later"))), named)
                    holding("maybe", fields(SetupField("of", club.nullable(), Var.Value(null))), named)
                    holding("many", fields(SetupField("of", listType(club), Var.Value(emptyList<Any>()))), named)
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("firm")).filter { it.code == "held_type" }.map { it.message } shouldBe
                listOf("What this points to can be dropped, so it needs a type that can be empty: add a `?`, or use a list.")
            for (name in listOf("maybe", "many")) errorsOn(demo.named(name)).shouldBeEmpty()
        }
    }

    test("a field cannot have the name of a variable that has the thing as its first key") {
        val number = { name: String -> SetupField(name, intUse, Var.Value(0)) }
        val page =
            setup("fields-keyed") {
                formulaPage {
                    val club = thingType(holding("Club", fields(number("base"), number("rank"), number("bank")), keyed("name" to textUse)))
                    variable("base", kept = keyed("club" to club))
                    variable("rank", kept = keyed("name" to textUse, "club" to club))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("Club")).map { it.code to it.message } shouldBe
                listOf("field_name" to "The variable `base` has this as its first key, so `.base` after one could mean both.")
            for (name in listOf("base", "rank")) errorsOn(demo.named(name)).shouldBeEmpty()
        }
    }
}
