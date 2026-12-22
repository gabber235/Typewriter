package com.typewritermc.formula.eval

import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.testing.boolean
import com.typewritermc.formula.testing.failure
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.nullable
import com.typewritermc.formula.testing.run
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe

private fun value(evaluation: Evaluation<Any?>) = (evaluation as Evaluation.Value).value

val RandomFormulaTest by testSuite {
    test("each roll in a formula is a new one, and evaluating it again gives the same") {
        val rolls = "[random(1, 1000), random(1, 1000), random(1, 1000)]"
        val first = value(run(rolls, listType(int))) as List<*>
        first.distinct().size shouldBe 3
        value(run(rolls, listType(int))) shouldBe first
    }

    test("a roll between two bounds is one roll, compared with both") {
        (value(run("(1..4000).count { 4 < random(1, 10) < 6 }", int)) in 320..480) shouldBe true
        value(run("(1..2000).any { 6 < random(1, 10) < 5 }", boolean)) shouldBe false
        value(run("(1..2000).any { 0 < random(1, 10) < random(11, 20) < 11 }", boolean)) shouldBe false
    }

    test("a roll reaches both ends and nothing past them") {
        val rolls = value(run("(1..400).map { random(-1, 2) }", listType(int))) as List<*>
        rolls.toSet() shouldBe setOf(-1, 0, 1, 2)
        value(run("random(4, 4)", int)) shouldBe 4
        value(run("(1..50).map { random(-2_147_483_648, 2_147_483_647) }.distinct().size", int)) shouldBe 50
    }

    test("a chance of 0 never happens, of 1 always does, and one between does about that often") {
        value(run("(1..200).any { chance(0.0) }", boolean)) shouldBe false
        value(run("(1..200).all { chance(1.0) }", boolean)) shouldBe true
        value(run("(1..4000).count { chance(0.25) }", int)).let { it as Int in 900..1100 } shouldBe true
    }

    test("a list gives one of its items, a sample without repeats, and the same items in another order") {
        value(run("[3, 5, 7].randomOrNull()", nullable(int))).let { it in listOf(3, 5, 7) } shouldBe true
        val sample = value(run("(1..50).toList().sample(20)", listType(int))) as List<*>
        sample.distinct().size shouldBe 20
        val shuffled = value(run("(1..50).toList().shuffled()", listType(int))) as List<*>
        shuffled shouldNotBe (1..50).toList()
        shuffled.toSet() shouldBe (1..50).toSet()
        (value(run("[1, 2].sample(9)", listType(int))) as List<*>).toSet() shouldBe setOf(1, 2)
    }

    test("a weight makes an item that much more likely, and one without a weight above zero is never chosen") {
        val drawn = value(run("(1..4000).map { [0, 1, 3, -2].weightedRandomOrNull { it } ?: 9 }", listType(int))) as List<*>
        drawn.toSet() shouldBe setOf(1, 3)
        (drawn.count { it == 3 } in 2850..3150) shouldBe true
        val heavy = "[2_147_483_647, 2_147_483_646].weightedRandomOrNull { it }"
        (value(run(heavy, nullable(int))) in listOf(2_147_483_647, 2_147_483_646)) shouldBe true
    }

    test("choosing from nothing gives nothing") {
        value(run("[1].filter { it > 1 }.randomOrNull()", nullable(int))) shouldBe null
        value(run("[1, 2].weightedRandomOrNull { 0 }", nullable(int))) shouldBe null
        value(run("[1, 2].sample(0)", listType(int))) shouldBe emptyList<Int>()
    }

    for ((source, expected, message) in listOf(
        Triple("random(2, 1)", int, "Cannot roll from 2 to 1."),
        Triple("[1].sample(-1)", listType(int), "Cannot draw -1 items."),
        Triple("chance(1.5)", boolean, "A chance goes from 0 to 1, not 1.5."),
    )) {
        test("$source fails") { run(source, expected).failure shouldBe FormulaFailure.ProviderThrew(message) }
    }
}
