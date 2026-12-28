package com.typewritermc.realm.formula

import com.typewritermc.formula.Parameter
import com.typewritermc.identity.SessionDefinition
import com.typewritermc.realm.routeFixtureCatalog
import com.typewritermc.realm.testing.booleanUse
import com.typewritermc.realm.testing.declares
import com.typewritermc.realm.testing.entryRef
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.fieldKey
import com.typewritermc.realm.testing.formulaPage
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.keyed
import com.typewritermc.realm.testing.listType
import com.typewritermc.realm.testing.setType
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.textUse
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.Type
import com.typewritermc.types.floatScalar
import com.typewritermc.types.functionUse
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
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
                    variable("twice", kept = keyed("member" to player, "member" to textUse))
                }
            }
        withSetup(page, catalog = routeFixtureCatalog) { demo ->
            settle()
            errorsOn(demo.named("nameless")).map { it.code to it.message } shouldBe listOf("key_name" to "A key needs a name.")
            errorsOn(demo.named("twice")).map { it.code to it.message } shouldBe
                listOf("key_name" to "Another key is already called `member`.")
        }
    }
}
