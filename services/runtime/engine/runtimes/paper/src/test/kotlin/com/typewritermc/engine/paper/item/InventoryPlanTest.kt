package com.typewritermc.engine.paper.item

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe

val InventoryPlanTest by testSuite {
    test("an exact amount comes from the first slots that hold it, and splits only the last one") {
        val tickets = listOf(SlotAmount(2, 3), SlotAmount(9, 4), SlotAmount(40, 5))

        tickets.taking(3) shouldBe listOf(SlotAmount(2, 3))
        tickets.taking(5) shouldBe listOf(SlotAmount(2, 3), SlotAmount(9, 2))
        tickets.taking(12) shouldBe tickets
    }

    test("nothing is taken when all slots together hold too few") {
        listOf(SlotAmount(2, 3), SlotAmount(9, 4)).taking(8).shouldBeNull()
        emptyList<SlotAmount>().taking(1).shouldBeNull()
    }

    test("an item fills up stacks like it before it takes empty slots") {
        val alike = listOf(SlotAmount(5, 60), SlotAmount(7, 64))

        placing(10, stackSize = 64, alike, empty = listOf(0, 1)) shouldBe listOf(SlotAmount(5, 4), SlotAmount(0, 6))
    }

    test("more than one stack can hold is spread over empty slots") {
        placing(3, stackSize = 1, alike = emptyList(), empty = listOf(4, 6, 8)) shouldBe
            listOf(SlotAmount(4, 1), SlotAmount(6, 1), SlotAmount(8, 1))
    }

    test("nothing is placed when not all of it fits, also beside a stack that is over its size") {
        placing(5, stackSize = 64, alike = listOf(SlotAmount(5, 60)), empty = emptyList()).shouldBeNull()
        placing(1, stackSize = 16, alike = listOf(SlotAmount(5, 20)), empty = emptyList()).shouldBeNull()
    }
}
