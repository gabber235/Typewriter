package com.typewritermc.realm.operation

import com.typewritermc.authoring.GraphPlacement
import com.typewritermc.authoring.PlacementAnchor
import com.typewritermc.realm.authoring.GraphMember
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

val GraphGroupPlacementTest by testSuite {
    test("empty destinations honor the anchor and preserve group geometry") {
        val group = listOf(GraphPlacement(10, 5, 3, 2), GraphPlacement(16, 8, 2, 4))
        val placed = GraphGroupPlacement.place(group.cards(), emptyList(), PlacementAnchor(0.0, 0.0))
        placed[1].x - placed[0].x shouldBe 6
        placed[1].y - placed[0].y shouldBe 3
        placed.map { it.width to it.height } shouldBe group.map { it.width to it.height }
        placed shouldBe listOf(GraphPlacement(-4, -3, 3, 2), GraphPlacement(2, 0, 2, 4))
    }

    test("an anchor is a place a creator saw, so a neighbour does not move the group") {
        val neighbour = GraphPlacement(0, 0, 4, 1)
        val placed = GraphGroupPlacement.place(listOf(GraphPlacement(30, 9, 4, 1)), listOf(neighbour), PlacementAnchor(6.0, 0.5))
        placed shouldBe listOf(GraphPlacement(4, 0, 4, 1))
    }

    test("copies sharing an existing graph move as one group to free space") {
        val group = listOf(GraphPlacement(0, 0, 3, 2), GraphPlacement(5, 1, 2, 2))
        val obstacles = group + GraphPlacement(-4, -2, 3, 6)
        val placed = GraphGroupPlacement.place(group.cards(), obstacles.cards(), null)
        placed.all { copy -> obstacles.none { copy.intersectsWithGap(it) } } shouldBe true
        placed[1].x - placed[0].x shouldBe 5
        placed[1].y - placed[0].y shouldBe 1
        GraphGroupPlacement.place(group.cards(), obstacles.cards(), null) shouldBe placed
    }

    test("a group inside a huge obstacle lands just past its nearest edge, the same way every time") {
        val obstacle = GraphPlacement(-1_000_000, -1_000_000, 2_000_000, 2_000_000)
        val group = listOf(GraphPlacement(0, 0, 1, 1))
        val placed = GraphGroupPlacement.place(group.cards(), listOf(obstacle).cards(), null)
        placed shouldBe listOf(GraphPlacement(1_000_001, 0, 1, 1))
        GraphGroupPlacement.place(group.cards(), listOf(obstacle).cards(), null) shouldBe placed
    }

    test("placement near integer limits stays representable") {
        val obstacle = GraphPlacement(Int.MAX_VALUE - 2, 0, 2, 2)
        val placed = GraphGroupPlacement.place(listOf(obstacle).cards(), listOf(obstacle).cards(), null).single()
        placed.intersectsWithGap(obstacle) shouldBe false
    }

    test("a card may be placed on a carrier, clear of the cards already on it") {
        val area = GraphMember(GraphPlacement(0, 0, 20, 20), carries = true)
        val resident = GraphMember(GraphPlacement(8, 8, 4, 2))
        val placed =
            GraphGroupPlacement
                .place(listOf(GraphMember(GraphPlacement(0, 0, 4, 2))), listOf(area, resident), PlacementAnchor(10.0, 9.0))
                .single()

        placed.intersectsWithGap(resident.placement) shouldBe false
        (placed.x in 0..16 && placed.y in 0..18) shouldBe true
    }

    test("a carrier is placed clear of every card and carrier, so it never takes one along by accident") {
        val card = GraphMember(GraphPlacement(0, 0, 4, 2))
        val area = GraphMember(GraphPlacement(6, 0, 8, 6), carries = true)
        val placed = GraphGroupPlacement.place(listOf(GraphMember(GraphPlacement(0, 0, 8, 6), carries = true)), listOf(card, area), null)

        listOf(card, area).none { placed.single().intersectsWithGap(it.placement) } shouldBe true
    }
}

private fun List<GraphPlacement>.cards() = map { GraphMember(it) }
