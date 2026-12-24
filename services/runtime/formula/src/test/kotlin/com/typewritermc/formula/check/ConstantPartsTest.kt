package com.typewritermc.formula.check

import com.typewritermc.formula.testing.check
import com.typewritermc.formula.testing.int
import com.typewritermc.formula.testing.listType
import com.typewritermc.formula.testing.reward
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly

/** What can be asked on its own while a formula is written: the largest parts that build a value and read nothing. */
val ConstantPartsTest by testSuite {
    // Rows: source, expected type, its constant parts as written.
    for ((source, expected, parts) in listOf(
        Triple("Reward(gold = 1 + 2)", reward, listOf("Reward(gold = 1 + 2)")),
        Triple("1 + 2", int, emptyList()),
        Triple("Reward(gold = level)", reward, emptyList()),
        Triple("[Reward(gold = level), Reward(gold = 2)]", listType(reward), listOf("Reward(gold = 2)")),
        Triple("if (flag) Reward(gold = 1) else Reward(gold = 2)", reward, listOf("Reward(gold = 1)", "Reward(gold = 2)")),
        Triple("items.map { Reward(gold = 1) }", listType(reward), listOf("Reward(gold = 1)")),
        // Only a running engine has a live value, also one that names nobody.
        Triple("Reward(gold = pulse.all.size)", reward, emptyList()),
    )) {
        test("the constant parts of `$source` are $parts") {
            val checked = check(source, expected)

            checked.problems.shouldBeEmpty()
            checked.tree.constantParts().map { source.substring(it.span.start, it.span.end) } shouldContainExactly parts
        }
    }
}
