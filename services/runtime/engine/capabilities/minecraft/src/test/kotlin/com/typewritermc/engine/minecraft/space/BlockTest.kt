package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.BlockFormulas.block
import com.typewritermc.engine.minecraft.space.BlockFormulas.center
import com.typewritermc.engine.minecraft.space.BlockFormulas.chunkX
import com.typewritermc.engine.minecraft.space.BlockFormulas.chunkZ
import com.typewritermc.engine.minecraft.space.BlockFormulas.direction
import com.typewritermc.engine.minecraft.space.BlockFormulas.inChunk
import com.typewritermc.engine.minecraft.space.BlockFormulas.minus
import com.typewritermc.engine.minecraft.space.BlockFormulas.neighbor
import com.typewritermc.engine.minecraft.space.BlockFormulas.neighbors
import com.typewritermc.engine.minecraft.space.BlockFormulas.offset
import com.typewritermc.engine.minecraft.space.BlockFormulas.opposite
import com.typewritermc.engine.minecraft.space.BlockFormulas.plus
import com.typewritermc.engine.minecraft.space.BlockFormulas.rotation
import com.typewritermc.engine.minecraft.space.BlockFormulas.topCenter
import com.typewritermc.engine.minecraft.space.BlockFormulas.vector
import com.typewritermc.engine.minecraft.space.FacingFormulas.forward
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe

val BlockTest by testSuite {
    test("a point below zero lies in the block below it, not the one toward zero") {
        Vec3(-0.5, 64.9, -1.0).block shouldBe BlockVec(-1, 64, -1)
        Position(overworld, -0.1, -0.1, 0.1, 0f, 0f).block shouldBe BlockLocation(overworld, -1, -1, 0)
    }

    test("the centre of a block and standing on it are different places") {
        val block = BlockLocation(overworld, -1, 64, 2)
        block.center shouldBe Location(overworld, -0.5, 64.5, 2.5)
        block.topCenter shouldBe Location(overworld, -0.5, 65.0, 2.5)
        block.topCenter.block shouldBe block.neighbor(Direction.Up)
    }

    test("a coordinate no block has fails instead of ending up at the edge") {
        shouldThrow<ArithmeticException> { Vec3(3e9, 0.0, 0.0).block }
        shouldThrow<ArithmeticException> { BlockVec(Int.MAX_VALUE, 0, 0).neighbor(Direction.East) }
    }

    test("a neighbour keeps the world, and a step back returns") {
        val block = BlockLocation(arena, 0, 0, 0)
        block.neighbor(Direction.North, 3) shouldBe BlockLocation(arena, 0, 0, -3)
        Direction.entries.forEach { side -> block.neighbor(side).neighbor(side.opposite) shouldBe block }
        BlockVec(0, 0, 0).neighbors shouldContainExactlyInAnyOrder
            listOf(
                BlockVec(1, 0, 0),
                BlockVec(-1, 0, 0),
                BlockVec(0, 1, 0),
                BlockVec(0, -1, 0),
                BlockVec(0, 0, 1),
                BlockVec(0, 0, -1),
            )
    }

    test("blocks add offsets, and differ only within one world") {
        val block = BlockLocation(overworld, 1, 2, 3)
        val moved = block + BlockVec(1, 1, 1)
        moved shouldBe BlockLocation(overworld, 2, 3, 4)
        moved - block shouldBe BlockVec(1, 1, 1)
        (BlockLocation(arena, 2, 3, 4) - block).shouldBeNull()
    }

    test("chunks count down below zero, and a block's place in its chunk stays from 0 to 15") {
        val block = BlockVec(-1, 70, 16)
        block.chunkX shouldBe -1
        block.chunkZ shouldBe 1
        block.inChunk shouldBe BlockVec(15, 70, 0)
    }

    test("a side, its offset and its facing agree") {
        Direction.entries.forEach { side ->
            side.offset.vector.direction shouldBe side
            side.rotation.forward shouldBe side.vector
        }
        Vec3(0.2, -0.9, 0.3).direction shouldBe Direction.Down
        Vec3(0.0, 0.0, 0.0).direction.shouldBeNull()
    }
}
