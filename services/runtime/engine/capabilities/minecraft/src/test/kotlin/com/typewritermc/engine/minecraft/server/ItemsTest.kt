package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.item.Food
import com.typewritermc.engine.minecraft.item.ItemDefaults
import com.typewritermc.engine.minecraft.item.MaxStackSize
import com.typewritermc.engine.minecraft.item.Rarity
import com.typewritermc.engine.minecraft.item.RarityTier
import com.typewritermc.engine.minecraft.key.ComponentType
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe

private val SURVIVAL = Engine(EngineId("survival"))
private val COMMON = Rarity(RarityTier.Common)
private val SOUND = ComponentType.of("break_sound")
private val MODIFIERS = ComponentType.of("attribute_modifiers")

val ItemsTest by testSuite {
    val items =
        mapOf(
            ItemType.of("stone") to ItemDefaults(setOf(MaxStackSize(64), COMMON), setOf(SOUND)),
            ItemType.of("dirt") to ItemDefaults(setOf(MaxStackSize(64), COMMON), setOf(SOUND)),
            ItemType.of("sand") to ItemDefaults(setOf(MaxStackSize(64), COMMON), setOf(SOUND)),
            ItemType.of("clay") to ItemDefaults(setOf(MaxStackSize(64), COMMON), setOf(SOUND)),
            ItemType.of("bread") to ItemDefaults(setOf(MaxStackSize(64), COMMON, Food(5, 6f, false)), setOf(SOUND)),
            ItemType.of("sword") to ItemDefaults(setOf(MaxStackSize(1), COMMON), setOf(SOUND, MODIFIERS)),
            // One lacks all that most have, and of one the server's own value cannot be read.
            ItemType.of("bare") to ItemDefaults(emptySet(), emptySet()),
            ItemType.of("odd") to ItemDefaults(setOf(COMMON), setOf(MaxStackSize.type)),
        )

    test("a report says of each item exactly what the server said of it") {
        items.reportedBy(SURVIVAL).facts() shouldBe items
        emptyMap<ItemType, ItemDefaults>().reportedBy(SURVIVAL).facts() shouldBe emptyMap()
    }

    test("a creator and a formula read how many of an item fit in a stack, and that the server could not tell") {
        val facts = Items.facts(items.reportedBy(SURVIVAL)).shouldNotBeNull()
        val describe = Items.describe.shouldNotBeNull()

        fun stackOf(item: String) = facts.getValue(ItemType.of(item)).let { it.maxStack to describe(it) }

        stackOf("sword") shouldBe (1 to "at most 1 in a stack")
        stackOf("stone") shouldBe (64 to "at most 64 in a stack")
        stackOf("odd") shouldBe (null to "unknown stack size")
    }

    test("what most items have is stored once") {
        val report = items.reportedBy(SURVIVAL)

        report.shared shouldBe ItemDefaults(setOf(MaxStackSize(64), COMMON), setOf(SOUND))
        report.items.getValue(ItemType.of("stone")) shouldBe ItemDifference(emptySet(), emptySet(), emptySet())
    }
}
