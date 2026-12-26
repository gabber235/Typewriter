package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.Item
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe

private data class Ruby(
    val level: Int,
    override val amount: Int,
) : Item {
    override fun withAmount(amount: Int): Ruby = copy(amount = amount)
}

private data class Coin(
    override val amount: Int,
) : Item {
    override fun withAmount(amount: Int): Coin = copy(amount = amount)
}

val PluginFormTest by testSuite {
    test("a stack has the form of the one plugin that recognises it, or none") {
        listOf(Ruby(level = 2, amount = 3)).only(3) shouldBe Ruby(level = 2, amount = 3)
        emptyList<Item>().only(3).shouldBeNull()
    }

    test("a stack two plugins claim is refused instead of picking one") {
        shouldThrow<Unfaithful> { listOf(Ruby(level = 2, amount = 3), Coin(3)).only(3) }.problems.single().reason shouldBe
            "More than one plugin says this item is theirs: Ruby, Coin."
    }

    test("a form with another amount than the stack is refused") {
        shouldThrow<Unfaithful> { listOf(Coin(1)).only(3) }.problems.single().reason shouldBe
            "The plugin says these are 1 items instead of 3."
    }
}
