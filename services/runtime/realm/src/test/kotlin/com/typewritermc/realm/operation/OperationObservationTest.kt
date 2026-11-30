package com.typewritermc.realm.operation

import com.typewritermc.authoring.with
import com.typewritermc.realm.authoring.record
import com.typewritermc.realm.edit.PAIR_FIRST
import com.typewritermc.realm.edit.link
import com.typewritermc.realm.edit.node
import com.typewritermc.realm.edit.nodeCatalog
import com.typewritermc.realm.edit.pairRelation
import com.typewritermc.realm.edit.path
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldStartWith
import skirout.editor.v1.type_catalog.DataValue
import skirout.kernel.v1.resource_id.ResourceId

val OperationObservationTest by testSuite {
    val quest = ResourceId(value = "quest")

    val saved = mapOf(quest to record(name = "Quest"))

    test("an overlay that replaces and removes the same resource is refused") {
        overlayRefusal(saved, upserts = saved, removals = setOf(quest)) shouldBe "An overlay cannot replace and remove the same resource"
    }

    test("an overlay that removes a resource the saved state does not hold is refused") {
        overlayRefusal(saved, removals = setOf(ResourceId(value = "missing"))) shouldBe "An overlay removes an unknown resource"
    }

    test("an overlay whose resource holds a field its type lacks is refused") {
        overlayRefusal(
            saved,
            upserts = mapOf(quest to record(name = "Quest").with("unknown", DataValue.StringValueWrapper("stray"))),
        ) shouldStartWith
            "An overlay holds values or links the realm refuses"
    }

    test("an overlay is accepted while a link it does not touch is broken") {
        val broken = ResourceId(value = "broken")
        val outside = ResourceId(value = "outside")
        val edited = ResourceId(value = "edited")
        val seed = mapOf(broken to node(first = link(PAIR_FIRST, outside, path("second"))), outside to node(), edited to node())

        overlayRefusal(seed, upserts = mapOf(edited to node(label = "edited")), catalog = nodeCatalog(pairRelation())) shouldBe null
    }

    test("an overlay that breaks a link it writes is refused") {
        val source = ResourceId(value = "source")
        val outside = ResourceId(value = "outside")
        val seed = mapOf(source to node(), outside to node())

        overlayRefusal(
            seed,
            upserts = mapOf(source to node(first = link(PAIR_FIRST, outside, path("second")))),
            catalog = nodeCatalog(pairRelation()),
        ) shouldStartWith "An overlay holds values or links the realm refuses"
    }

    test("judging an overlay costs the links it touches, however many links the realm holds") {
        val atHundred = overlayJudgeWork(pairs = 100)
        val atFourHundred = overlayJudgeWork(pairs = 400)
        println("graph work of judging an overlay that adds a pair: 100 pairs $atHundred, 400 $atFourHundred")

        atFourHundred shouldBe atHundred
    }
}
