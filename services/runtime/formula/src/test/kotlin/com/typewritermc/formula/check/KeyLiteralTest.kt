package com.typewritermc.formula.check

import com.typewritermc.discovery.LiteralName
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.testing.CheckerWorld
import com.typewritermc.formula.testing.WorldResource
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.checkerResources
import com.typewritermc.formula.testing.function
import com.typewritermc.formula.testing.item
import com.typewritermc.formula.testing.problem
import com.typewritermc.formula.testing.refType
import com.typewritermc.formula.testing.shouldAnswer
import com.typewritermc.formula.testing.smithType
import com.typewritermc.formula.testing.string
import com.typewritermc.formula.testing.type
import com.typewritermc.types.named
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import skirout.editor.v1.type_catalog.TypeUse

/** Values a formula writes out by name, such as `mine.gem.ruby`. */
val KeyLiteralTest by testSuite {
    val gem =
        LiteralName("mine", "gem", checkNotNull(item.named).definition) { written ->
            require(written.none(Char::isUpperCase)) { "Write `$written` in small letters." }
            "a $written"
        }

    fun world(resources: List<WorldResource> = checkerResources) =
        object : FormulaEnvironment by CheckerWorld(resources) {
            override fun literal(
                domain: String,
                name: String,
            ) = gem.takeIf { it.domain == domain && it.name == name }
        }

    test("a written value has its type, its place and nothing to read") {
        val checked = check("mine.gem.ruby", item, world())

        checked shouldAnswer type(item)
        checked.tree shouldBe KeyLiteral(gem.type, "a ruby", item, TextSpan(0, 13))
        checked.reads.isPure shouldBe true
        check("mine.gem.`mypack:ruby`", item, world()).tree shouldBe KeyLiteral(gem.type, "a mypack:ruby", item, TextSpan(0, 22))
    }

    test("members read on from a written value") {
        check("mine.gem.ruby.is_ok", boolean, world()) shouldAnswer type(boolean)
    }

    test("a spelling that means nothing is a problem at that spelling") {
        check("mine.gem.Ruby", item, world()) shouldAnswer problem("formula_invalid_literal", at = 9..13)
    }

    test("a real name wins from a written value") {
        val resources = checkerResources + WorldResource("mine", refType(smithType))

        check("mine.gem.ruby", item, world(resources)) shouldAnswer problem("formula_unknown_member", at = 5..8)
        val local: TypeUse = function(context = listOf("mine" to string), result = item)
        check("mine.gem.ruby", local, world()) shouldAnswer problem("formula_unknown_member", at = 5..8)
    }

    test("the tree says every value a formula writes out") {
        val checked = check("[mine.gem.ruby, mine.gem.opal]", null, world())
        val literals = generateSequence(listOf(checked.tree)) { nodes -> nodes.flatMap { it.parts }.ifEmpty { null } }.flatten()

        literals.filterIsInstance<KeyLiteral>().map { it.value }.toList() shouldBe listOf("a ruby", "a opal")
    }
}
