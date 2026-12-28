package com.typewritermc.formula.check

import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.door
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.joined
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.player
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.string
import com.typewritermc.formula.testing.type
import com.typewritermc.types.ResourceId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.TypeUse

private val clan = item
private val shop = door

/** Every stored row of a variable, asked with `.all`, and which of them a filter asks for. */
val RowsTest by testSuite {
    val world =
        CheckerWorld(
            checkerResources +
                listOf(
                    WorldResource("Clan", clan, keys = mapOf("name" to string), fields = mapOf("points" to int)),
                    WorldResource("clan", nullable(clan), keys = mapOf("protagonist" to player), row = joined),
                    WorldResource(
                        "Shop",
                        shop,
                        keys = mapOf("title" to string, "clan" to clan),
                        fields = mapOf("stock" to int, "open" to boolean),
                    ),
                ),
        )

    fun asking(
        source: String,
        result: TypeUse,
    ) = check(source, function(context = listOf("protagonist" to player, "club" to clan), result = result), world)

    fun rows(source: String): EveryRow {
        val checked = asking(source, listType(if ("Shop" in source) shop else joined))
        checked.problems shouldBe emptyList()
        return checked.tree
            .everyPart()
            .filterIsInstance<EveryRow>()
            .single()
    }

    test("a row gives its keys and its value by name, and a row with fields is the thing itself") {
        asking("clan.all", listType(joined)) shouldAnswer type(listType(joined))
        asking("clan.all.map { it.protagonist }", listType(player)) shouldAnswer type(listType(player))
        asking("clan.all.map { it.value }", listType(nullable(clan))) shouldAnswer type(listType(nullable(clan)))
        asking("Shop.all.filter { it.stock > 5 }.map { it.title }", listType(string)) shouldAnswer type(listType(string))
        asking("clan.all", listType(joined)).reads.stored shouldBe true
        asking("clan.all", listType(joined)).reads.context shouldBe emptySet()
        asking("club.all", listType(joined)) shouldAnswer problem("formula_type_mismatch")
    }

    test("a filter asks only for the rows whose keys and value equal something that stays the same for every row") {
        for (source in listOf(
            "clan.all.filter { it.value == club }",
            "clan.all.filter { row -> club == row.value and row.protagonist != protagonist }",
        )) {
            val asked = rows(source)
            (asked.value as LocalRead).name shouldBe "club"
            asked.keys shouldBe emptyMap()
        }
        rows("clan.all.filter { it.protagonist == protagonist }").keys.keys shouldBe setOf("protagonist")
        val shops = rows("Shop.all.filter { it.title == \"Baker\" and it.clan == club and it.open }")
        shops.keys.keys shouldBe setOf("title", "clan")
        shops.value shouldBe null
        shops.variable shouldBe ResourceId("Shop")
    }

    test("a filter that asks for something else reads every row") {
        val every =
            listOf(
                "clan.all",
                "clan.all.filter { it.value == club or it.protagonist == protagonist }",
                "clan.all.filter { it.value != club }",
                "clan.all.filter { it.value == null }",
                "clan.all.filter { it.value == it.value }",
                "clan.all.filter { let other = it.value; other == club }",
                "Shop.all.filter { it.stock == 5 }",
            )
        for (source in every) rows(source).let { listOf(it.keys.size, it.value) } shouldBe listOf(0, null)
    }
}

private fun CheckedExpression.everyPart(): List<CheckedExpression> = listOf(this) + parts.flatMap { it.everyPart() }
