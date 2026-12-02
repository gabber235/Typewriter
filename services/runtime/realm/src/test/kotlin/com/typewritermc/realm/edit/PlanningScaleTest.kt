package com.typewritermc.realm.edit

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.longs.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe

val PlanningScaleTest by testSuite {
    test("planning a child added to a parent asks for type work linear in how many children the parent owns") {
        val atHundred = typeWorkOfAdding(children = 100)
        val atTwoHundred = typeWorkOfAdding(children = 200)
        val atFourHundred = typeWorkOfAdding(children = 400)
        println("type work of planning an added child: 100 children $atHundred, 200 $atTwoHundred, 400 $atFourHundred")

        // Linear work grows by the same amount for each child; work squared in the children grows twice as fast each
        // time the parent doubles.
        atFourHundred - atTwoHundred shouldBeLessThanOrEqual 2 * (atTwoHundred - atHundred)
    }

    test("judging a save costs the links it changed, however many children the parent owns") {
        val atHundred = judgeWorkOfAdding(children = 100)
        val atTwoHundred = judgeWorkOfAdding(children = 200)
        val atFourHundred = judgeWorkOfAdding(children = 400)
        println("graph work of judging an added child: 100 children $atHundred, 200 $atTwoHundred, 400 $atFourHundred")

        atTwoHundred shouldBe atHundred
        atFourHundred shouldBe atHundred
    }

    test("finding what one link of a parent may point at asks for type work along its path, however many children the parent owns") {
        // Operations ask this once per link of a page, so work that grew with the page would make them cost its size squared.
        typeWorkOfOneLinkTarget(children = 400) shouldBe typeWorkOfOneLinkTarget(children = 10)
    }
}
