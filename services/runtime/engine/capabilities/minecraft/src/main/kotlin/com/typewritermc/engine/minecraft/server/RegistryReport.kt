package com.typewritermc.engine.minecraft.server

import com.typewritermc.engine.minecraft.key.BlockTag
import com.typewritermc.engine.minecraft.key.BlockType
import com.typewritermc.engine.minecraft.key.Enchantment
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.engine.minecraft.key.EntityTypeTag
import com.typewritermc.engine.minecraft.key.GameRule
import com.typewritermc.engine.minecraft.key.ItemTag
import com.typewritermc.engine.minecraft.key.ItemType
import com.typewritermc.identity.Engine
import com.typewritermc.stored.GuardedTransaction
import com.typewritermc.stored.Key
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Transaction
import com.typewritermc.stored.replace
import com.typewritermc.types.TypewriterType

/**
 * What [engine] has of every kind of key but its worlds, items and blocks. [keys] holds the kinds a server says nothing
 * more about, by the label of the kind, and each of the others has its own field. A kind that is missing or null is one
 * this server cannot list, so nobody may say it lacks a key of it. One that is empty is known to have none. They share one
 * report, so a reload never leaves a recipe of before it beside a tag of after it. [members] gives all that is in the tags.
 */
@TypewriterType(id = REGISTRY_REPORT_TYPE_ID)
data class RegistryReport(
    @Key override val engine: Engine,
    val keys: Map<String, Set<String>>,
    val itemTags: Map<ItemTag, TagContents<ItemTag, ItemType>>? = null,
    val blockTags: Map<BlockTag, TagContents<BlockTag, BlockType>>? = null,
    val entityTypeTags: Map<EntityTypeTag, TagContents<EntityTypeTag, EntityType>>? = null,
    val enchantments: Map<Enchantment, EnchantmentFacts>? = null,
    val gameRules: Map<GameRule, GameRuleFacts>? = null,
) : ServerReport

/** The [items] in one item tag, also those another tag in it brings. */
@TypewriterType(id = ITEM_TAG_FACTS_TYPE_ID)
data class ItemTagFacts(
    val items: Set<ItemType>,
)

/** The [blocks] in one block tag, also those another tag in it brings. */
@TypewriterType(id = BLOCK_TAG_FACTS_TYPE_ID)
data class BlockTagFacts(
    val blocks: Set<BlockType>,
)

/** The [entityTypes] in one entity type tag, also those another tag in it brings. */
@TypewriterType(id = ENTITY_TYPE_TAG_FACTS_TYPE_ID)
data class EntityTypeTagFacts(
    val entityTypes: Set<EntityType>,
)

/** The levels the game itself gives an enchantment. An item can still hold a higher one, so no check refuses it. */
@TypewriterType(id = ENCHANTMENT_FACTS_TYPE_ID)
data class EnchantmentFacts(
    val minLevel: Int,
    val maxLevel: Int,
) {
    init {
        require(minLevel <= maxLevel) { "An enchantment has at least one level." }
    }
}

/** What a game rule is set to. */
@TypewriterType(id = GAME_RULE_FACTS_TYPE_ID)
data class GameRuleFacts(
    val valueType: GameRuleValue,
)

/** The values a game rule takes. The game has only the first two, and [Other] is what a plugin or a later game adds. */
@TypewriterType(id = GAME_RULE_VALUE_TYPE_ID)
enum class GameRuleValue { TrueOrFalse, WholeNumber, Other }

@Transaction
context(tx: GuardedTransaction)
fun reportRegistries(
    report: RegistryReport,
    run: String,
) {
    tx.replace(registryReport(report.engine), report, run)
}

const val REGISTRY_REPORT_TYPE_ID = "84c55bf590c2416ab9acd016d84df8da"
const val ITEM_TAG_FACTS_TYPE_ID = "632c067813f0467c85497980f06d60cb"
const val BLOCK_TAG_FACTS_TYPE_ID = "f09d08548a6f4f13bcf689e19514e5d8"
const val ENTITY_TYPE_TAG_FACTS_TYPE_ID = "d1904e72477a48128c588b0b63e17423"
const val ENCHANTMENT_FACTS_TYPE_ID = "3f0ac809ecc2439e809a12abd567a834"
const val GAME_RULE_FACTS_TYPE_ID = "7036b889906a4c4bac11d51b7a2c9225"
const val GAME_RULE_VALUE_TYPE_ID = "ec8120d4dca9497a83c3a0e4fc8fd5b4"
