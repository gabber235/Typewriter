package com.typewritermc.engine.minecraft.key

import com.typewritermc.types.TypewriterType

// What a server holds in code or a datapack. Which of them exist differs per release and per server.

/** A kind of item. The block of the same name is a [BlockType]. */
@JvmInline
@TypewriterType(id = ITEM_TYPE_TYPE_ID)
value class ItemType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ItemType>("item type", "minecraft:diamond", ::ItemType)
}

/** A kind of block, without the state it is in. */
@JvmInline
@TypewriterType(id = BLOCK_TYPE_TYPE_ID)
value class BlockType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<BlockType>("block type", "minecraft:oak_log", ::BlockType)
}

/** A kind of entity. */
@JvmInline
@TypewriterType(id = ENTITY_TYPE_TYPE_ID)
value class EntityType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<EntityType>("entity type", "minecraft:zombie", ::EntityType)
}

/** A kind of particle, without the options some kinds take. */
@JvmInline
@TypewriterType(id = PARTICLE_TYPE_TYPE_ID)
value class ParticleType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ParticleType>("particle type", "minecraft:flame", ::ParticleType)
}

/** A status effect, without its strength or duration. */
@JvmInline
@TypewriterType(id = POTION_EFFECT_TYPE_TYPE_ID)
value class PotionEffectType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<PotionEffectType>("potion effect type", "minecraft:speed", ::PotionEffectType)
}

/** A brewed potion, which can give several effects. */
@JvmInline
@TypewriterType(id = POTION_TYPE_ID)
value class Potion(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Potion>("potion", "minecraft:strong_swiftness", ::Potion)
}

/** An enchantment, without its level. */
@JvmInline
@TypewriterType(id = ENCHANTMENT_TYPE_ID)
value class Enchantment(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Enchantment>("enchantment", "minecraft:sharpness", ::Enchantment)
}

/** A number entities have, such as their speed or health. */
@JvmInline
@TypewriterType(id = ATTRIBUTE_TYPE_ID)
value class Attribute(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Attribute>("attribute", "minecraft:max_health", ::Attribute)
}

/** What kind of harm damage is. */
@JvmInline
@TypewriterType(id = DAMAGE_TYPE_TYPE_ID)
value class DamageType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<DamageType>("damage type", "minecraft:fall", ::DamageType)
}

/** A biome. */
@JvmInline
@TypewriterType(id = BIOME_TYPE_ID)
value class Biome(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Biome>("biome", "minecraft:desert", ::Biome)
}

/** The rules a world is made with. A world itself is a `World`. */
@JvmInline
@TypewriterType(id = DIMENSION_TYPE_ID)
value class Dimension(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Dimension>("dimension type", "minecraft:overworld", ::Dimension)
}

/** A generated structure. */
@JvmInline
@TypewriterType(id = STRUCTURE_TYPE_ID)
value class Structure(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Structure>("structure", "minecraft:village_plains", ::Structure)
}

/** An advancement. */
@JvmInline
@TypewriterType(id = ADVANCEMENT_TYPE_ID)
value class Advancement(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Advancement>("advancement", "minecraft:story/mine_stone", ::Advancement)
}

/** A recipe. */
@JvmInline
@TypewriterType(id = RECIPE_TYPE_ID)
value class Recipe(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Recipe>("recipe", "minecraft:bread", ::Recipe)
}

/** A table that rolls items. */
@JvmInline
@TypewriterType(id = LOOT_TABLE_TYPE_ID)
value class LootTable(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<LootTable>("loot table", "minecraft:chests/simple_dungeon", ::LootTable)
}

/** A game rule, without its value. */
@JvmInline
@TypewriterType(id = GAME_RULE_TYPE_ID)
value class GameRule(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<GameRule>("game rule", "minecraft:keep_inventory", ::GameRule)
}

/** A statistic. Some count for one item, block or entity, which is not part of the key. */
@JvmInline
@TypewriterType(id = STATISTIC_TYPE_ID)
value class Statistic(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Statistic>("statistic", "minecraft:walk_one_cm", ::Statistic)
}

/** The work of a villager. */
@JvmInline
@TypewriterType(id = VILLAGER_PROFESSION_TYPE_ID)
value class VillagerProfession(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<VillagerProfession>("villager profession", "minecraft:librarian", ::VillagerProfession)
}

/** The clothing a villager gets from its biome. */
@JvmInline
@TypewriterType(id = VILLAGER_TYPE_TYPE_ID)
value class VillagerType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<VillagerType>("villager type", "minecraft:plains", ::VillagerType)
}

/** The picture of a painting. */
@JvmInline
@TypewriterType(id = PAINTING_VARIANT_TYPE_ID)
value class PaintingVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<PaintingVariant>("painting variant", "minecraft:kebab", ::PaintingVariant)
}

/** The shape of an armor trim. */
@JvmInline
@TypewriterType(id = TRIM_PATTERN_TYPE_ID)
value class TrimPattern(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<TrimPattern>("trim pattern", "minecraft:coast", ::TrimPattern)
}

/** The material of an armor trim. */
@JvmInline
@TypewriterType(id = TRIM_MATERIAL_TYPE_ID)
value class TrimMaterial(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<TrimMaterial>("trim material", "minecraft:gold", ::TrimMaterial)
}

/** A pattern on a banner. */
@JvmInline
@TypewriterType(id = BANNER_PATTERN_TYPE_ID)
value class BannerPattern(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<BannerPattern>("banner pattern", "minecraft:creeper", ::BannerPattern)
}

/** A song a jukebox plays. */
@JvmInline
@TypewriterType(id = JUKEBOX_SONG_TYPE_ID)
value class JukeboxSong(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<JukeboxSong>("jukebox song", "minecraft:cat", ::JukeboxSong)
}

/** The call of a goat horn. */
@JvmInline
@TypewriterType(id = INSTRUMENT_TYPE_ID)
value class Instrument(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Instrument>("instrument", "minecraft:ponder_goat_horn", ::Instrument)
}

/** A dialog a datapack defines. */
@JvmInline
@TypewriterType(id = DIALOG_ID_TYPE_ID)
value class DialogId(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<DialogId>("dialog", "minecraft:server_links", ::DialogId)
}

/** A kind of item component, such as a name or the food an item is. */
@JvmInline
@TypewriterType(id = COMPONENT_TYPE_TYPE_ID)
value class ComponentType(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ComponentType>("component type", "minecraft:custom_name", ::ComponentType)
}

const val ITEM_TYPE_TYPE_ID = "01a2ad91d7347136854445410f68bcbe"
const val BLOCK_TYPE_TYPE_ID = "01a2ad91d7347cc7828b19c43fb13b33"
const val ENTITY_TYPE_TYPE_ID = "01a2ad91d7347f509d980ad769078b5b"
const val PARTICLE_TYPE_TYPE_ID = "01a2ad91d73477968d13ca7bc15726b8"
const val POTION_EFFECT_TYPE_TYPE_ID = "01a2ad91d7347d33aebcdd605555e70e"
const val POTION_TYPE_ID = "01a2ad91d734728e9b10c0ee0e4843d3"
const val ENCHANTMENT_TYPE_ID = "01a2ad91d7347cb0b7b5aeee7f761484"
const val ATTRIBUTE_TYPE_ID = "01a2ad91d7347eda8e779e1b010f131c"
const val DAMAGE_TYPE_TYPE_ID = "01a2ad91d7347c599fd06e0bc9af1b8d"
const val BIOME_TYPE_ID = "01a2ad91d73470cfa5ea72ca2c02ebdf"
const val DIMENSION_TYPE_ID = "01a2ad91d734725ba341f437c3aeb4fa"
const val STRUCTURE_TYPE_ID = "01a2ad91d7347e3eb9a06dbfc9fb922d"
const val ADVANCEMENT_TYPE_ID = "01a2ad91d7347d2abefbc8e006676e06"
const val RECIPE_TYPE_ID = "01a2ad91d7347e44a955d58e3a8d7599"
const val LOOT_TABLE_TYPE_ID = "01a2ad91d7347e868e8a890c4f5f6461"
const val GAME_RULE_TYPE_ID = "01a2ad91d7347d3198d676f195e8bbf2"
const val STATISTIC_TYPE_ID = "01a2ad91d7347be4bbe4e61f2e17a748"
const val VILLAGER_PROFESSION_TYPE_ID = "01a2ad91d7347267b5b8a7dcc0389ad3"
const val VILLAGER_TYPE_TYPE_ID = "01a2ad91d7347f89a97dd682d0008534"
const val PAINTING_VARIANT_TYPE_ID = "01a2ad91d7347a31932d69e3d8d4468e"
const val TRIM_PATTERN_TYPE_ID = "01a2ad91d7347fc7b9d61451d4690bea"
const val TRIM_MATERIAL_TYPE_ID = "01a2ad91d73476daa836d99df61d4ad6"
const val BANNER_PATTERN_TYPE_ID = "01a2ad91d73473d49a7e5ccd48cf57cf"
const val JUKEBOX_SONG_TYPE_ID = "01a2ad91d73477b48f71fe5766168a7c"
const val INSTRUMENT_TYPE_ID = "01a2ad91d7347cda8843a3837ab1bb2e"
const val DIALOG_ID_TYPE_ID = "01a2ad91d7347d30a30e32ce4430aaf4"
const val COMPONENT_TYPE_TYPE_ID = "01a2ad91d73478a38ab6a36d338bb9b3"
