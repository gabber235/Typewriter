package com.typewritermc.realm.edit

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.longs.shouldBeLessThanOrEqual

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
}
