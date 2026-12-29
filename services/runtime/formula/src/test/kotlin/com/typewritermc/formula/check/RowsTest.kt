package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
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
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.qualified
import com.typewritermc.types.template
import com.typewritermc.types.toTemplate
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

private val clan = item
private val shop = door

/** The type parameter of a `filter` that an extension declares. */
private val own = TypeTemplate.ParameterWrapper(ParameterKey(owner = TypeDefinitionId.qualified("formula-test", "Own.filter"), index = 0))

/** What that one takes, which looks exactly like the standard one. */
private val OWN_FILTER =
    FunctionTypeTemplate(
        context = listOf(FunctionParameterTemplate(name = "this", type = StandardTypes.list.template(listOf(own)))),
        parameters =
            listOf(
                FunctionParameterTemplate(
                    name = "predicate",
                    type =
                        TypeTemplate.createFunction(
                            context = emptyList(),
                            parameters = listOf(FunctionParameterTemplate(name = "", type = own)),
                            result = boolean.toTemplate(),
                        ),
                ),
            ),
        result = StandardTypes.list.template(listOf(own)),
    )

/** Every stored row of a variable, asked with `.all`, and which of them a filter asks for. */
val RowsTest by testSuite {
    val world =
        CheckerWorld(
            checkerResources +
                listOf(
                    WorldResource(
                        "Clan",
                        clan,
                        keys = mapOf("name" to string),
                        fields = mapOf("points" to int, "leader" to nullable(player)),
                    ),
                    WorldResource("clan", nullable(clan), keys = mapOf("protagonist" to player), row = joined),
                    WorldResource(
                        "Shop",
                        shop,
                        keys = mapOf("title" to string, "clan" to clan),
                        fields = mapOf("stock" to int, "open" to boolean),
                    ),
                    WorldResource("visit", int, keys = mapOf("name" to string, "protagonist" to player), row = joined),
                ),
        )

    fun asking(
        source: String,
        result: TypeUse,
    ) = check(
        source,
        function(context = listOf("protagonist" to player, "club" to clan, "perhaps" to nullable(clan)), result = result),
        world,
    )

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

    test("a function of an extension that is called filter as well gets every row") {
        val standard = world.functions("filter").first()
        val own =
            FormulaFunction(standard.name, standard.typeParameters.map { it.copy(key = own.value) }, OWN_FILTER, emptySet()) {
                error("The checker does not run providers.")
            }
        val foreign =
            object : FormulaEnvironment by world {
                override fun functions(name: String) = if (name == own.name) listOf(own) else world.functions(name)
            }
        val checked =
            check("clan.all.filter { it.value == club }", function(context = listOf("club" to clan), result = listType(joined)), foreign)
        checked.problems shouldBe emptyList()
        checked.tree
            .everyPart()
            .filterIsInstance<EveryRow>()
            .single()
            .value shouldBe null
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
        rows("clan.all.filter { perhaps != null and it.value == perhaps }").value.shouldBeInstanceOf<LocalRead>().name shouldBe "perhaps"
        val known = rows("if (perhaps != null) clan.all.filter { it.protagonist == perhaps.leader } else []")
        known.keys.keys shouldBe setOf("protagonist")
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
                // Only what the filter asks first makes sure that there is a leader to compare with.
                "clan.all.filter { perhaps != null and it.protagonist == perhaps.leader }",
                // The name of a part of the row is not the row.
                "visit.all.filter { (_, held) -> held != null and held.name == \"Red\" }",
            )
        every.filter { source -> rows(source).let { it.keys.isNotEmpty() || it.value != null } } shouldBe emptyList()
    }
}

internal fun CheckedExpression.everyPart(): List<CheckedExpression> = listOf(this) + parts.flatMap { it.everyPart() }
