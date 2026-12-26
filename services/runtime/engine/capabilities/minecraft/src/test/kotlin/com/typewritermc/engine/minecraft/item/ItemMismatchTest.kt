package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemFormulas.without
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.ItemType
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.seconds

val ItemMismatchTest by testSuite {
    val old = GameVersion(1, 21, 4)
    val new = GameVersion(26, 3)
    val sword = MinecraftItem(ItemType.of("iron_sword"))
    val weapon = Weapon(itemDamagePerAttack = 1, disableBlockingFor = 5.seconds)

    test("a component newer than the server is named with the release it needs") {
        sword.with(weapon).mismatches(old) shouldBe
            listOf(ItemMismatch(listOf("minecraft:weapon"), "It needs Minecraft 1.21.5 or newer."))
        sword.with(weapon).mismatches(new).shouldBeEmpty()
    }

    test("removing a component an older server never had changes nothing there, so it fits") {
        sword.without(Weapon.type).mismatches(old).shouldBeEmpty()
    }

    test("a problem inside a held item says where that item is") {
        val chest = MinecraftItem(ItemType.of("chest")).with(Container(mapOf(4 to sword.with(weapon))))
        chest.mismatches(old).map { it.path } shouldBe listOf(listOf("minecraft:container", "4", "minecraft:weapon"))
    }

    test("before 1.21.5 a component can hide only when it has its own switch and the item sets it") {
        val enchantments = Enchantments(mapOf(Enchantment.of("sharpness") to 1))
        val hidden = TooltipDisplay(hideTooltip = false, hidden = setOf(Enchantments.type))

        sword
            .with(enchantments)
            .with(hidden)
            .mismatches(old)
            .shouldBeEmpty()
        sword.with(hidden).mismatches(old) shouldBe
            listOf(
                ItemMismatch(
                    listOf("minecraft:tooltip_display"),
                    "Before Minecraft 1.21.5 `minecraft:enchantments` can only be hidden on an item that sets it itself.",
                ),
            )
        sword.with(food()).with(TooltipDisplay(false, setOf(Food.type))).mismatches(old) shouldBe
            listOf(
                ItemMismatch(
                    listOf("minecraft:tooltip_display"),
                    "Minecraft can hide `minecraft:food` on its own only from 1.21.5.",
                ),
            )
        sword.with(hidden).mismatches(new).shouldBeEmpty()
    }

    test("before 1.21.5 the additional lines can only be hidden together") {
        fun hiding(types: Set<ComponentType>) = sword.with(TooltipDisplay(hideTooltip = false, hidden = types)).mismatches(old)

        hiding(TooltipDisplay.ADDITIONAL).shouldBeEmpty()
        hiding(TooltipDisplay.ADDITIONAL - Container.type).size shouldBe TooltipDisplay.ADDITIONAL.size - 1
    }

    test("a list of mixed tags needs the release that can store one") {
        fun tagged(vararg tags: Nbt) = sword.with(CustomData(Nbt.Compound(mapOf("list" to Nbt.Items(tags.toList())))))

        tagged(Nbt.IntValue(1), Nbt.IntValue(2)).mismatches(old).shouldBeEmpty()
        tagged(Nbt.IntValue(1), Nbt.Text("two")).mismatches(old) shouldBe
            listOf(ItemMismatch(listOf("minecraft:custom_data"), "Before Minecraft 1.21.5 a list holds tags of one kind."))
        tagged(Nbt.IntValue(1), Nbt.Text("two")).mismatches(new).shouldBeEmpty()
    }
}

private fun food() = Food(nutrition = 1, saturation = 0f, canAlwaysEat = true)
