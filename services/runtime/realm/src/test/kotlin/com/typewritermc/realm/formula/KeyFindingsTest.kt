package com.typewritermc.realm.formula

import com.typewritermc.events.StoredVariableFields
import com.typewritermc.formula.Parameter
import com.typewritermc.formula.ParameterDefinition
import com.typewritermc.formula.execution.thingType
import com.typewritermc.identity.IdDefinition
import com.typewritermc.identity.SessionDefinition
import com.typewritermc.identity.ThingDefinition
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.commit
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.record
import com.typewritermc.realm.testing.setType
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeRejected
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.testkit.setup.fields
import com.typewritermc.types.Type
import com.typewritermc.types.floatScalar
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.NullableTypeUse
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse

private val fraction = floatScalar(FloatWidth.SIXTY_FOUR).use

private val spot =
    declares {
        record {
            field("x", intUse)
            field("sign", textUse)
        }
    }
private val rank =
    declares {
        union {
            case("Member")
            case("Officer") { field("since", intUse) }
        }
    }
private val home = declares { record { field("owner", player) } }
private val claim =
    declares {
        union {
            case("Free")
            case("Taken") { field("by", player) }
        }
    }
private val place = declares { record { field("x", fraction) } }
private val tree = declares { record("tree") { field("branches", listType(id("tree").use())) } }

/** What a creator reads about the keys of a variable while writing them. */
val KeyFindingsTest by testSuite {
    test("whatever is one of a few or can be counted, written or pointed at is a key, also inside a record") {
        val page =
            setup("keys-fine") {
                formulaPage {
                    customType("spot", spot)
                    customType("rank", rank)
                    val types =
                        listOf(player, intUse, textUse, booleanUse, ScalarKind.TIMESTAMP.use, entryRef) +
                            listOf(spot.on(named("spot")).use, rank.on(named("rank")).use)
                    variable("kept", kept = types.mapIndexed { index, type -> Parameter("key$index", Type(type)) })
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("kept")).shouldBeEmpty()
        }
    }

    test("a type that can never be a key is found at the type, and says what in it is in the way") {
        val page =
            setup("keys-refused") {
                formulaPage {
                    customType("place", place)
                    customType("tree", tree)
                    val refused: Map<String, TypeUse> =
                        mapOf(
                            "fraction" to fraction,
                            "decimal" to ScalarKind.DECIMAL.use,
                            "list" to listType(intUse),
                            "team" to setType(player),
                            "maybe" to TypeUse.NullableWrapper(NullableTypeUse(value = player)),
                            "function" to functionUse(result = intUse),
                            "type" to ScalarKind.TYPE.use,
                            "place" to place.on(named("place")).use,
                            "tree" to tree.on(named("tree")).use,
                        )
                    for ((name, type) in refused) variable("by_$name", kept = keyed("first" to player, "second" to type))
                }
            }
        val number = "a number with a fraction"
        val expected =
            mapOf(
                "fraction" to "A key cannot be $number.",
                "decimal" to "A key cannot be $number.",
                "list" to "A key cannot be a list.",
                "team" to "A key cannot be a set.",
                "maybe" to "A key cannot be a value that may be missing.",
                "function" to "A key cannot be a function.",
                "type" to "A key cannot be a type.",
                "place" to "A key cannot be a type that holds $number.",
                "tree" to "A key cannot be a type that holds a list.",
            )
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            expected.keys.associateWith { name -> errorsOn(demo.named("by_$name")).map { it.code to it.message } } shouldBe
                expected.mapValues { (_, message) -> listOf("key_type" to message) }
        }
    }

    test("a record or a choice that holds a player is no key, because nothing would find its rows when that player is reset") {
        val page =
            setup("keys-holding") {
                formulaPage {
                    customType("home", home)
                    customType("claim", claim)
                    customType("street") { field("first", home.on(named("home")).use) }
                    alias("owner", player)
                    customType("shop") { field("owner", fieldKey(named("owner"))) }
                    customType("visit") { field("session", SessionDefinition.id.use()) }
                    variable("by_player", kept = keyed("first" to fieldKey(named("owner"))))
                    for (type in listOf("home", "claim", "street", "shop", "visit")) {
                        variable("by_$type", kept = keyed("first" to fieldKey(named(type))))
                    }
                }
            }
        val message = "A key cannot be a type that holds a player. Make the player a key of its own."
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("by_player")).shouldBeEmpty()
            for (type in listOf("home", "claim", "street", "shop")) {
                errorsOn(demo.named("by_$type")).map { it.code to it.message } shouldBe listOf("key_type" to message)
            }
            errorsOn(demo.named("by_visit")).map { it.message } shouldBe
                listOf("A key cannot be a type that holds an identity. Make the identity a key of its own.")
        }
    }

    test("a key needs a name, and one no other key of the variable has") {
        val page =
            setup("keys-named") {
                formulaPage {
                    variable("nameless", kept = keyed("" to player, "guild" to textUse))
                    variable("kept", kept = keyed("value" to textUse, "previous" to textUse))
                    variable("twice", kept = keyed("member" to player, "member" to textUse))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("nameless")).map { it.code to it.message } shouldBe listOf("key_name" to "A key needs a name.")
            errorsOn(demo.named("kept")).map { it.code to it.message } shouldBe
                listOf("value", "previous").map { "key_name" to "A key cannot be called `$it`, since that is what is kept for the keys." }
            errorsOn(demo.named("twice")).map { it.code to it.message } shouldBe
                listOf("key_name" to "Another key is already called `member`.")
        }
    }

    test("a thing is a key while its variable has fields") {
        val page =
            setup("keys-things") {
                formulaPage {
                    val club = thingType(holding("Club", fields(), keyed("name" to textUse)))
                    val coins = thingType(variable("coins", kept = keyed("name" to textUse)))
                    variable("rank", kept = keyed("club" to club, "member" to player))
                    variable("saved", kept = keyed("of" to coins))
                    variable("lost", kept = keyed("of" to ThingDefinition.id.use(listOf(intUse))))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            for (name in listOf("Club", "rank")) errorsOn(demo.named(name)).shouldBeEmpty()
            errorsOn(demo.named("saved")).map { it.code to it.message } shouldBe
                listOf("key_type" to "`coins` holds one value, so its name is no type.")
            errorsOn(demo.named("lost")).map { it.code to it.message } shouldBe
                listOf("key_type" to "This is a thing of no variable, so nothing can be stored here.")
        }
    }

    test("a variable cannot be its own key, and one that would lead back to it is refused") {
        val page =
            setup("keys-circle") {
                formulaPage {
                    holding("Self", fields(), keyed("of" to thingsOf("Self")))
                    holding("Club", fields(), keyed("of" to thingsOf("Town")))
                    holding("Town", fields(), keyed("of" to thingsOf("Land")))
                    holding("Land", fields())
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("Self")).map { it.code to it.message } shouldBe
                listOf("derived_type_loop" to "The type used here is computed from itself.")
            val land = demo.named("Land")
            val before = record(land)
            val keys = encoder.encode(listType(ParameterDefinition.id.use()), keyed("of" to thingType(demo.named("Club"))))
            commit(
                EditIntent.createSetValue(at = StoredVariableFields.keys.path.on(land), value = keys),
            ).shouldBeRejected("derived_type_loop")
            record(land) shouldBe before
        }
    }

    test("only a variable with fields has an Id, and it has one") {
        val id = IdDefinition.id.use()
        val page =
            setup("keys-id") {
                formulaPage {
                    holding("Party", fields(), keyed("id" to id))
                    holding("Twice", fields(), keyed("id" to id, "other" to id))
                    variable("coins", kept = keyed("id" to id))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("Party")).shouldBeEmpty()
            errorsOn(demo.named("Twice")).map { it.code to it.message } shouldBe
                listOf("key_type" to "Another key is already an `Id`, and one is enough to tell each from the others.")
            errorsOn(demo.named("coins")).map { it.code to it.message } shouldBe
                listOf("key_type" to "An `Id` is for a variable with fields, since a change makes each one.")
        }
    }
}
