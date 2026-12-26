package com.typewritermc.formula.check

import com.typewritermc.discovery.LiteralName
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.FunctionReads
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.player
import com.typewritermc.identity.EngineDefinition
import com.typewritermc.types.named
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeTemplate

/** Which values a formula writes out, and what has to hold on a server before the formula gets to each. */
val WrittenValuesTest by testSuite {
    val gem = LiteralName("mine", "gem", checkNotNull(item.named).definition) { it }

    /** What a server says of a gem, so a formula can ask how deep it lies there. */
    val depth =
        FormulaFunction(
            name = "depth",
            typeParameters = emptyList(),
            signature =
                FunctionTypeTemplate(
                    context =
                        listOf(
                            FunctionParameterTemplate(name = "this", type = item.toTemplate()),
                            FunctionParameterTemplate(name = "engine", type = EngineDefinition.id.use().toTemplate()),
                        ),
                    parameters = emptyList(),
                    result = int.toTemplate(),
                ),
            defaulted = emptySet(),
            reads = FunctionReads(reported = true),
        ) { error("The checker test world does not run providers.") }
    val there =
        FormulaFunction(
            name = "isOnServer",
            typeParameters = emptyList(),
            signature = depth.signature.copy(result = boolean.toTemplate()),
            defaulted = emptySet(),
            reads = FunctionReads(reported = true, presence = true),
        ) { error("The checker test world does not run providers.") }
    val reported = listOf(depth, there).associateBy { it.name }
    val base = CheckerWorld()
    val world =
        object : FormulaEnvironment by base {
            override fun literal(
                domain: String,
                name: String,
            ) = gem.takeIf { it.domain == domain && it.name == name }

            override fun functions(name: String) = reported[name]?.let(::listOf) ?: base.functions(name)
        }
    val given = function("asked" to boolean, "level" to int, context = listOf("protagonist" to player), result = item)

    /** Each value [source] writes out, with its conditions as they are written, and null for one only a run tells. */
    fun written(source: String): List<Pair<String, List<String?>>> {
        val checked = check(source, given, world)
        checked.problems.shouldBeEmpty()
        return checked.tree.writtenValues().map { found ->
            source.of(found.value) to found.conditions.map { it?.let(source::of) }
        }
    }

    val always = emptyList<String?>()

    test("a value a formula always gets to has no condition") {
        written("mine.gem.ruby") shouldContainExactly listOf("mine.gem.ruby" to always)
    }

    test("a branch is reached while its condition about servers holds, and the other while it does not") {
        written("if (mine.gem.ruby.depth > 3) { mine.gem.opal } else { mine.gem.jade }") shouldContainExactly
            listOf(
                "mine.gem.ruby" to always,
                "mine.gem.opal" to listOf("mine.gem.ruby.depth > 3"),
                "mine.gem.jade" to listOf("mine.gem.ruby.depth > 3"),
            )
    }

    test("a value a formula only asks a server for is not one it writes out") {
        written("if (mine.gem.opal.isOnServer) { mine.gem.opal } else { mine.gem.jade }") shouldContainExactly
            listOf(
                "mine.gem.opal" to listOf("mine.gem.opal.isOnServer"),
                "mine.gem.jade" to listOf("mine.gem.opal.isOnServer"),
            )
    }

    test("a condition on anything else is one only a run tells, and hides no other") {
        written("if (asked && mine.gem.ruby.depth > 3) { mine.gem.opal } else { mine.gem.jade }") shouldContainExactly
            listOf(
                "mine.gem.ruby" to listOf(null),
                "mine.gem.opal" to listOf(null, "mine.gem.ruby.depth > 3"),
                "mine.gem.jade" to listOf(null),
            )
    }

    test("a condition reads the names bound before it, unless a run binds them") {
        written("let deep = mine.gem.ruby.depth\nif (deep > 3) { mine.gem.opal } else { mine.gem.opal }")
            .drop(1) shouldContainExactly List(2) { "mine.gem.opal" to listOf("deep > 3") }
        written("let deep = level\nif (deep > 3) { mine.gem.opal } else { mine.gem.opal }") shouldContainExactly
            List(2) { "mine.gem.opal" to listOf(null) }
    }

    test("a later arm is reached only while no earlier one matched") {
        val arms = "when { mine.gem.ruby.depth > 3 -> mine.gem.opal\nasked -> mine.gem.jade\nelse -> mine.gem.onyx }"

        written(arms).drop(1) shouldContainExactly
            listOf(
                "mine.gem.opal" to listOf("mine.gem.ruby.depth > 3"),
                "mine.gem.jade" to listOf("mine.gem.ruby.depth > 3", null),
                "mine.gem.onyx" to listOf("mine.gem.ruby.depth > 3", null),
            )
    }

    test("an arm reads the subject, and what its guard asks counts for the arms after it") {
        written("when (mine.gem.ruby.depth) { 3 -> mine.gem.opal\nelse -> mine.gem.jade }").drop(1) shouldContainExactly
            listOf("mine.gem.opal" to listOf("3"), "mine.gem.jade" to listOf("3"))
        written("when { mine.gem.ruby.depth > 3 if asked -> mine.gem.opal\nelse -> mine.gem.jade }").drop(1) shouldContainExactly
            listOf("mine.gem.opal" to listOf("mine.gem.ruby.depth > 3", null), "mine.gem.jade" to listOf(null))
    }

    test("asking whether a server has a value does not need it there") {
        written("if (mine.gem.ruby.depth.orNull != null) { mine.gem.ruby } else { mine.gem.opal }") shouldContainExactly
            listOf(
                "mine.gem.ruby" to listOf("mine.gem.ruby.depth.orNull != null"),
                "mine.gem.opal" to listOf("mine.gem.ruby.depth.orNull != null"),
            )
    }
}

private fun String.of(part: CheckedExpression): String = substring(part.span.start, part.span.end)
