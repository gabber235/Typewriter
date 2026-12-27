package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.key.BlockTag
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.EntityTypeTag
import com.typewritermc.engine.minecraft.key.GameRule
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.engine.minecraft.key.LootTable
import com.typewritermc.engine.minecraft.key.MinecraftKeys
import com.typewritermc.engine.minecraft.key.NamespacedKey
import com.typewritermc.engine.minecraft.key.PigVariant
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.stored.Known
import com.typewritermc.stored.Reported
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe

@Suppress("UNCHECKED_CAST") // One kind is read as the others are.
val RegistriesTest by testSuite {
    val reported = listOf(Worlds, Items, Blocks) + Registries.all

    test("a server reports every kind of key once, except the one that names nothing a server lists") {
        reported.map { it.label } shouldContainExactlyInAnyOrder (MinecraftKeys.all - NamespacedKey).map { it.label }
        reported.map { it.key }.distinct().size shouldBe reported.size
    }

    test("a kind stays open to what no server knows exactly when its keys are") {
        reported.filter { it.open }.map { it.label } shouldContainExactlyInAnyOrder
            (MinecraftKeys.all - NamespacedKey).filter { it.open }.map { it.label }
    }

    test("a kind the server could not list is unknown, and one it listed as empty is known to have none") {
        val report =
            RegistryReport(
                Engine(EngineId("survival")),
                mapOf(EntityType.label to setOf("minecraft:pig", "mypack:ghost"), PigVariant.label to emptySet()),
            )

        fun facts(label: String) = Registries.all.single { it.label == label }.facts(report)

        facts(EntityType.label) shouldBe mapOf(EntityType("minecraft:pig") to Known, EntityType("mypack:ghost") to Known)
        facts(PigVariant.label) shouldBe emptyMap()
        facts(LootTable.label) shouldBe null
        // Which tags there are is known only with what is in them.
        facts(ItemTag.label) shouldBe null
    }

    test("a server says what is in a tag, how high an enchantment goes and what a game rule holds") {
        val logs = ItemTagFacts(setOf(ItemType.of("oak_log"), ItemType.of("birch_log")))
        val report =
            RegistryReport(
                Engine(EngineId("survival")),
                keys = emptyMap(),
                itemTags = mapOf(ItemTag.of("logs") to logs, ItemTag.of("mypack:nothing") to ItemTagFacts(emptySet())),
                blockTags = mapOf(BlockTag.of("dirt") to BlockTagFacts(setOf(BlockType.of("dirt")))),
                entityTypeTags = emptyMap(),
                enchantments =
                    mapOf(
                        Enchantment.of("sharpness") to EnchantmentFacts(1, 5),
                        Enchantment.of("mending") to EnchantmentFacts(1, 1),
                    ),
                gameRules = mapOf(GameRule.of("keep_inventory") to GameRuleFacts(GameRuleValue.TrueOrFalse)),
            )

        fun said(label: String): Map<String, String?> {
            val reported = Registries.all.single { it.label == label } as Reported<Any, RegistryReport, Any>
            val facts = reported.facts(report).orEmpty()
            return facts.entries.associate { (key, fact) -> reported.named(key) to reported.describe?.invoke(fact) }
        }

        said(ItemTag.label) shouldBe mapOf("minecraft:logs" to "2 items", "mypack:nothing" to "no items")
        said(BlockTag.label) shouldBe mapOf("minecraft:dirt" to "1 block")
        said(EntityTypeTag.label) shouldBe emptyMap()
        said(Enchantment.label) shouldBe mapOf("minecraft:sharpness" to "levels 1 to 5", "minecraft:mending" to "only level 1")
        said(GameRule.label) shouldBe mapOf("minecraft:keep_inventory" to "true or false")
    }
}
