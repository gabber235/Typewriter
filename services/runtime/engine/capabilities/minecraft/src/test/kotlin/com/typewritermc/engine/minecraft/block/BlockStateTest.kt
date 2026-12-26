package com.typewritermc.engine.minecraft.block

import com.typewritermc.engine.minecraft.block.BlockStateFormulas.blockState
import com.typewritermc.engine.minecraft.block.BlockStateFormulas.property
import com.typewritermc.engine.minecraft.key.BlockType
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

val BlockStateTest by testSuite {
    test("a block state reads as Minecraft writes it, with its type and every property") {
        blockState("minecraft:furnace[facing=north,lit=true]") shouldBe
            BlockState(BlockType("minecraft:furnace"), mapOf("facing" to "north", "lit" to "true"))
        blockState("minecraft:stone") shouldBe BlockState(BlockType("minecraft:stone"))
        blockState("mypack:lamp[]") shouldBe BlockState(BlockType("mypack:lamp"))
    }

    test("the order of the properties makes no other state, and a short key is the full one") {
        blockState("furnace[lit=true,facing=north]") shouldBe blockState("minecraft:furnace[facing=north,lit=true]")
    }

    test("a property a block does not have is missing") {
        val furnace = blockState("furnace[lit=true]")
        furnace.property("lit") shouldBe "true"
        furnace.property("waterlogged") shouldBe null
    }

    test("what Minecraft would refuse is refused, naming what was written") {
        val refused =
            listOf("", "furnace[", "furnace[lit]", "furnace[lit=]", "furnace[lit=true,lit=false]", "furnace[lit=true]x", "Furnace")
        refused.forEach { written ->
            withClue(written) {
                shouldThrow<IllegalArgumentException> { blockState(written) }.message shouldContain "`$written`"
            }
        }
    }
}
