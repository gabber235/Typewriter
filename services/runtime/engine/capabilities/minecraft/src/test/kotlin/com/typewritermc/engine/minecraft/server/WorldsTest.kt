package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.space.BlockLocation
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.World
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe

private val OVERWORLD = World("minecraft:overworld")
private val FACTS = WorldFacts(minHeight = -64, maxHeight = 320, environment = WorldEnvironment.Overworld)

val WorldsTest by testSuite {
    test("a point fits from the lowest block up to on top of the highest one") {
        fun problem(y: Double) = heightProblem(Location(OVERWORLD, 0.5, y, 0.5), FACTS)

        problem(-64.0) shouldBe null
        problem(320.0) shouldBe null
        problem(-64.5) shouldBe "This lies below `minecraft:overworld`, whose lowest block is at -64."
        problem(320.5) shouldBe "This lies above `minecraft:overworld`, which ends at height 320."
    }

    test("a block fits up to one below the end of its world") {
        fun problem(y: Int) = heightProblem(BlockLocation(OVERWORLD, 0, y, 0), FACTS)

        problem(-64) shouldBe null
        problem(319) shouldBe null
        problem(-65) shouldBe "This lies below `minecraft:overworld`, whose lowest block is at -64."
        problem(320) shouldBe "This block lies above `minecraft:overworld`, whose highest is at 319."
    }
}
