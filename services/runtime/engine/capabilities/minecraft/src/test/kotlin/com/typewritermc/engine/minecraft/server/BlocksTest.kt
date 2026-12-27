package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.block.BlockStateFormulas.blockState
import com.typewritermc.engine.minecraft.key.BlockType
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe

private val FURNACE =
    blockFacts(
        default = "minecraft:furnace[facing=north,lit=false]",
        states =
            listOf(
                "minecraft:furnace[facing=north,lit=true]",
                "minecraft:furnace[facing=north,lit=false]",
                "minecraft:furnace[facing=south,lit=true]",
                "minecraft:furnace[facing=south,lit=false]",
            ),
    )

val BlocksTest by testSuite {
    test("the properties of a block, every value of each and the default come from the states the server has") {
        FURNACE shouldBe
            BlockFacts(
                mapOf(
                    "facing" to BlockProperty(listOf("north", "south"), "north"),
                    "lit" to BlockProperty(listOf("true", "false"), "false"),
                ),
            )
        blockFacts("minecraft:stone", listOf("minecraft:stone")) shouldBe BlockFacts(emptyMap())
    }

    test("a state fits when the server's block has each property it sets, with that value") {
        propertyProblem(blockState("furnace[facing=south,lit=true]"), FURNACE) shouldBe null
        propertyProblem(blockState("furnace[lit=true]"), FURNACE) shouldBe null
        propertyProblem(blockState("furnace[powered=true]"), FURNACE) shouldBe "`minecraft:furnace` has no property `powered`."
        propertyProblem(blockState("furnace[facing=up]"), FURNACE) shouldBe
            "`facing` of `minecraft:furnace` cannot be `up`, only north, south."
    }

    test("a creator reads every option of a block, with what each property is by default") {
        optionsText(FURNACE) shouldBe "facing: north (default), south; lit: true, false (default)"
        optionsText(BlockFacts(emptyMap())) shouldBe "no properties"
    }

    test("a state is written as Minecraft reads it back") {
        stateText(blockState("furnace[lit=true,facing=south]")) shouldBe "minecraft:furnace[facing=south,lit=true]"
        stateText(blockState("stone")) shouldBe "minecraft:stone"
    }

    test("a block leads to each option its servers report, one property after the other") {
        val older = BlockFacts(mapOf("facing" to BlockProperty(listOf("north", "up"), "north")))

        fun from(
            text: String,
            vararg facts: BlockFacts = arrayOf(FURNACE),
        ) = statesFrom(text) { type -> facts.toList().takeIf { type == BlockType.of("furnace") }.orEmpty() }.map(::stateText)

        from("furnace") shouldBe
            listOf(
                "minecraft:furnace",
                "minecraft:furnace[facing=north]",
                "minecraft:furnace[facing=south]",
                "minecraft:furnace[lit=true]",
                "minecraft:furnace[lit=false]",
            )
        from("furnace[li") shouldBe listOf("minecraft:furnace[lit=true]", "minecraft:furnace[lit=false]")
        val lit =
            listOf(
                "minecraft:furnace[facing=south]",
                "minecraft:furnace[facing=south,lit=true]",
                "minecraft:furnace[facing=south,lit=false]",
            )
        from("minecraft:furnace[facing=south,") shouldBe lit
        from("minecraft:furnace[facing=south]") shouldBe lit
        from("furnace[facing=", FURNACE, older) shouldBe
            listOf("minecraft:furnace[facing=north]", "minecraft:furnace[facing=south]", "minecraft:furnace[facing=up]")
    }

    test("a text that is no block with reported properties leads nowhere") {
        listOf("", "Furn", "stone", "furnace[lit,", "furnace[lit=true,lit=false,").forEach { text ->
            statesFrom(text) { type -> listOf(FURNACE).filter { type == BlockType.of("furnace") } } shouldBe emptyList()
        }
    }

    test("a default the block never has is refused") {
        shouldThrow<IllegalArgumentException> { BlockProperty(listOf("true"), "false") }.message shouldBe
            "The default `false` is none of the values of its property."
    }
}
