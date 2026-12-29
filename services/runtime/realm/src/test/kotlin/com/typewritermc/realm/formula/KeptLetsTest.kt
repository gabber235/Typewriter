package com.typewritermc.realm.formula

import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.engine.events.linkTo
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.errorsOn
import com.typewritermc.realm.testing.intUse
import com.typewritermc.realm.testing.setFormula
import com.typewritermc.realm.testing.settle
import com.typewritermc.realm.testing.shouldBeCommitted
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.types.nullable
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.maps.shouldBeEmpty
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

private val asked = mapOf("protagonist" to player)

/** What a creator reads about each entry of a chain that has a problem, by its name. */
private suspend fun RealmFixture.problems(entries: Map<String, ResourceId>): Map<String, List<Pair<String, String>>> {
    settle()
    return entries.mapValues { (_, id) -> errorsOn(id).map { it.code to it.message } }.filterValues { it.isNotEmpty() }
}

/** Has the changes of [entry] say [source]. */
private suspend fun RealmFixture.change(
    entry: ResourceId,
    source: String,
) = commit(setFormula(ValueLocation.of(entry, ValuePath.root.field("changes").field("formula")), source)).shouldBeCommitted()

/** The `let`s at the top level of the changes of an entry, as its links and the entries behind it read them. */
val KeptLetsTest by testSuite {
    /** An entry whose changes name what `coins` had and gained, read by its link, behind it and on its refused link. */
    fun paying(
        name: String,
        refused: String = "true",
    ) = chain(name, variables = listOf("coins")) {
        val last = step("last", condition = reading("gained == 5 and pay.before > 3"))
        val next = step("next", next = listOf(linkTo(last)))
        val sorry = step("sorry", condition = reading(refused))
        val source = "let before = coins\ncoins += 5\nlet gained = coins - before\nif (gained > 9) { let inner = 1\ncoins -= inner }"
        val links = listOf(linkTo(next, reading("before > 3")))
        val pay = step("pay", next = links, changes = source, otherwise = listOf(linkTo(sorry)))
        mapOf("start" to happening("start", next = listOf(linkTo(pay))), "pay" to pay, "next" to next, "last" to last, "sorry" to sorry)
    }

    test("a link and the entries behind it read the lets of the changes, with the types those give them") {
        withSetup(paying("lets-read"), catalog = chainCatalog) { entries ->
            problems(entries).shouldBeEmpty()

            change(entries.getValue("pay"), "let before = coins > 3\nlet gained = 5")

            problems(entries).mapValues { (_, found) -> found.map { it.first } }.keys shouldBe setOf("pay", "last")

            change(entries.getValue("pay"), "let before = coins\nif (before > 3) { let gained = 5\ncoins += gained }")

            // It is no longer at the top level, so it stays in those changes.
            problems(entries).mapValues { (_, found) -> found.map { it.first } } shouldBe
                mapOf("last" to listOf("formula_output_unavailable"))
        }
    }

    test("the refused links read no let, since nothing was changed by then") {
        withSetup(paying("lets-refused", refused = "before > 3"), catalog = chainCatalog) { entries ->
            problems(entries).mapValues { (_, found) -> found.map { it.first } } shouldBe mapOf("sorry" to listOf("formula_unknown_name"))
        }
    }

    test("a let that a check can end the changes before may be missing, and a function stays where it is") {
        val content =
            chain("lets-kinds", variables = listOf("coins")) {
                val behind = step("behind", condition = reading("(after ?: 0) > 3 and double(3) == 6"))
                val bold = step("bold", next = listOf(linkTo(behind)), condition = reading("after > 3"))
                val source = "let some = [coins].firstOrNull() else coins += 1\nlet after = some\nlet double = { it: Int -> it * 2 }"
                val pay = step("pay", next = listOf(linkTo(bold)), changes = source)
                val start = happening("start", next = listOf(linkTo(pay)))
                mapOf("start" to start, "pay" to pay, "bold" to bold, "behind" to behind)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            problems(entries) shouldBe
                mapOf(
                    "bold" to listOf("formula_nullable_read" to "This may be null; use `?.` or `?:`"),
                    "behind" to
                        listOf("formula_kept_function" to "`double` is a function, which stays in the changes it is written in"),
                )
        }
    }

    test("a let needs a name that nothing else the entry gives already has") {
        val content =
            chain("lets-names", variables = listOf("coins")) {
                val source = "let amount = coins\nlet protagonist = 3\nlet refusal = 1\nlet fine = 2"
                mapOf("start" to step("start", inputs = asked + ("amount" to intUse), changes = source))
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            problems(entries).getValue("start").toSet() shouldBe
                setOf(
                    "kept_name" to "An input of this entry is called `amount`, so this `let` needs another name.",
                    "kept_name" to "An input of this entry is called `protagonist`, so this `let` needs another name.",
                    "kept_name" to "This entry itself gives `refusal` to what comes after it, so this `let` needs another name.",
                )
        }
    }

    test("changes in a round that read each other's lets are a problem of the way that brings none, not of the check") {
        val content =
            chain("lets-round", variables = listOf("coins")) {
                val back = step("back", changes = "let two = one + 1")
                val start = step("start", next = listOf(linkTo(back)), changes = "let one = back.two + 1")
                val first = happening("first", next = listOf(linkTo(start)))
                mapOf("first" to first, "start" to start, "back" to back)
            }
        withSetup(content, catalog = chainCatalog) { entries ->
            commit(setTriggers(entries.getValue("back"), triggersOf(entries.getValue("first")))).shouldBeCommitted()

            problems(entries).mapValues { (_, found) -> found.map { it.first } } shouldBe
                mapOf("start" to listOf("formula_output_sometimes"))
        }
    }
}
