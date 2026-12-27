package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.item.ItemFormulas.customData
import com.typewritermc.engine.minecraft.item.ItemFormulas.isLike
import com.typewritermc.engine.minecraft.item.ItemFormulas.text
import com.typewritermc.engine.minecraft.item.ItemFormulas.with
import com.typewritermc.engine.minecraft.item.ItemFormulas.without
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.types.Color
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe

val MinecraftItemTest by testSuite {
    val apple = MinecraftItem(ItemType.of("apple"))
    val food = Food(nutrition = 4, saturation = 2.4f, canAlwaysEat = false)

    test("setting a component replaces the one of its kind and takes back its removal") {
        val changed = apple.with(food).with(food.copy(nutrition = 8))
        changed.components shouldBe ItemComponents.Inherited(overrides = setOf(food.copy(nutrition = 8)))

        apple.without(Food.type).with(food).components shouldBe ItemComponents.Inherited(overrides = setOf(food))
    }

    test("removing a component is kept as a removal when defaults are inherited, and simply leaves an exact set") {
        apple.with(food).without(Food.type).components shouldBe ItemComponents.Inherited(removed = setOf(Food.type))

        val exact = apple.copy(components = ItemComponents.Exact(setOf(food, Glider)))
        exact.without(Food.type).components shouldBe ItemComponents.Exact(setOf(Glider))
    }

    test("a component reads as its own type, and a default the item does not set reads as null") {
        apple.with(food).components[Food] shouldBe food
        apple.components[Food].shouldBeNull()
        apple.with(food).components[Enchantments].shouldBeNull()
    }

    test("two components of one kind, and a kind both set and removed, are refused") {
        shouldThrow<IllegalArgumentException> {
            ItemComponents.Inherited(overrides = setOf(food, food.copy(nutrition = 1)))
        }.message shouldBe "An item sets each component once, but these are set twice: minecraft:food."
        shouldThrow<IllegalArgumentException> {
            ItemComponents.Inherited(overrides = setOf(food), removed = setOf(Food.type))
        }.message shouldBe "An item cannot both set and remove these components: minecraft:food."
        shouldThrow<IllegalArgumentException> { ItemComponents.Exact(setOf(food, food.copy(nutrition = 1))) }
    }

    test("inherited components apply as they are, so a default the server adds later stays") {
        val patch = ItemComponents.Inherited(overrides = setOf(food), removed = setOf(Glider.Address.type))
        patch.over(prototype = setOf(Food.type, Enchantable.type)) shouldBe patch
    }

    test("an exact set suppresses every other default of the destination, including one added later") {
        val later = ComponentType.of("added_later")
        ItemComponents.Exact(setOf(food)).over(prototype = setOf(Food.type, Enchantable.type, later)) shouldBe
            ItemComponents.Inherited(overrides = setOf(food), removed = setOf(Enchantable.type, later))
    }

    test("an active enchantment and a stored one stay different components") {
        val sharpness = mapOf(Enchantment.of("sharpness") to 3)
        val book = apple.with(StoredEnchantments(sharpness))
        book.components[Enchantments].shouldBeNull()
        book
            .with(Enchantments(sharpness))
            .components
            .own()
            .size shouldBe 2
    }

    test("the name a player gave and the name the item has are different components") {
        val named = apple.with(ItemName(RichText("Ticket")))
        named.components[CustomName].shouldBeNull()
        named.with(CustomName(RichText("Mine"))).components[ItemName] shouldBe ItemName(RichText("Ticket"))
    }

    test("a genuine ticket passes after a rename, and a lookalike without the marker does not") {
        val ticket = apple.with(CustomData(Nbt.Compound(mapOf("ticket" to Nbt.Text("ferry")))))
        ticket
            .with(CustomName(RichText("<red>Ferry ticket")))
            .copy(amount = 5)
            .customData
            ?.text("ticket") shouldBe "ferry"
        apple
            .with(CustomName(RichText("<red>Ferry ticket")))
            .customData
            ?.text("ticket")
            .shouldBeNull()
    }

    test("two items are alike when only their amount differs") {
        apple.isLike(apple.copy(amount = 12)) shouldBe true
        apple.isLike(apple.with(food)) shouldBe false
        apple.isLike(apple.without(Food.type)) shouldBe false
    }

    test("an item holds the amounts one stack can hold") {
        shouldThrow<IllegalArgumentException> { apple.copy(amount = 0) }
        shouldThrow<IllegalArgumentException> { apple.copy(amount = 100) }.message shouldBe
            "A stack holds 1 to 99 items, not 100."
    }

    test("items nest up to the limit and are refused beyond it") {
        fun nested(levels: Int): Item =
            (1 until levels).fold(apple as Item) { inner, _ ->
                MinecraftItem(ItemType.of("bundle")).with(BundleContents(listOf(inner)))
            }
        nested(MAX_ITEM_NESTING).amount shouldBe 1
        shouldThrow<IllegalArgumentException> { nested(MAX_ITEM_NESTING + 1) }.message shouldBe
            "Items can hold items at most $MAX_ITEM_NESTING deep."
    }

    test("values the game cannot store are refused when the component is made") {
        shouldThrow<IllegalArgumentException> { MaxStackSize(100) }
        shouldThrow<IllegalArgumentException> { Enchantments(mapOf(Enchantment.of("sharpness") to 0)) }
        shouldThrow<IllegalArgumentException> { Enchantments(mapOf(Enchantment.of("sharpness") to 256)) }
        shouldThrow<IllegalArgumentException> { Container(mapOf(256 to apple)) }
        shouldThrow<IllegalArgumentException> { OminousBottleAmplifier(5) }
        shouldThrow<IllegalArgumentException> { Lore(List(257) { RichText("") }) }
        shouldThrow<IllegalArgumentException> { DyedColor(Color(0x80FFFFFFu)) }
    }
}
