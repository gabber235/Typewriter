package com.typewritermc.realm.edit

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.longs.shouldBeLessThanOrEqual

// One preparation reads its staged state through one graph that advances with each staged write, so what a write costs
// does not grow with the writes staged before it, and a commit between two writes changes nothing about that.
val StagingCostTest by testSuite {
    listOf(false, true).forEach { commitBetween ->
        test(
            "staging writes costs graph work linear in the writes, ${if (commitBetween) "with" else "without"} a commit between every two",
        ) {
            val work = listOf(100, 200, 400).associateWith { stagingWork(it, commitBetween) }
            println("staging graph work with commits between: $commitBetween, $work")

            // Linear: writes 201 to 400 cost at most twice what writes 101 to 200 did, where a quadratic cost takes four times.
            withClue("writes 201 to 400 against writes 101 to 200") {
                work.getValue(400) - work.getValue(200) shouldBeLessThanOrEqual 2 * (work.getValue(200) - work.getValue(100))
            }
        }
    }
}
