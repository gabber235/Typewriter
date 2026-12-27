package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.item.CustomName
import com.typewritermc.engine.minecraft.item.FoundItem
import com.typewritermc.engine.minecraft.item.InventoryFormulas.isAlike
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.MinecraftItem
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

// Items are compared without a game, so Adventure says here what two texts really are.
val AlikeTextTest by testSuite {
    fun alike(
        one: String,
        other: String,
    ): Boolean {
        val paper = MinecraftItem(ItemType.of("paper"))
        return FoundItem(paper.with(CustomName(RichText(one)))).isAlike(paper.with(CustomName(RichText(other))))
    }

    fun shown(text: String) = RichText(text).toComponent().meaning()

    test("two ways to write a name are alike when the game shows one component for both") {
        for ((one, other) in listOf(
            "<red>Ferry" to "<color:red>Fer</color><#FF5555>ry",
            "<b><i>a</i></b>" to "<italic><bold>a",
            "<gradient:red:blue>abc</gradient>" to "<gradient:#FF5555:#5555FF>abc",
            "a<br>b" to "a\nb",
            "<red>a<reset>b" to "<red>a</red>b",
            "<embed:'<red>a'>b" to "<red>a</red>b",
        )) {
            withClue("$one and $other") {
                shown(one) shouldBe shown(other)
                alike(one, other) shouldBe true
            }
        }
    }

    test("names that differ in something a preview does not show are not alike") {
        for ((one, other) in listOf(
            "a" to "<!i>a",
            "a" to "<i:false>a",
            "a" to "<click:run_command:'/warp'>a",
            "<hover:show_text:'b'>a" to "<hover:show_text:'c'>a",
            "a" to "<font:ferry:sign>a",
            "a" to "<shadow:red>a",
            "a" to "<insert:b>a",
            "a" to "<embed:'<!i>a'>",
            "<lang:ferry.fare:'5'>" to "<lang:ferry.fare:'6'>",
            "<key:key.jump>" to "key.jump",
        )) {
            withClue("$one and $other") {
                (shown(one) == shown(other)) shouldBe false
                alike(one, other) shouldBe false
            }
        }
    }
}
