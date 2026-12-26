package com.typewritermc.engine.minecraft.key

import com.typewritermc.types.TypewriterType

// A tag names a group of keys. It is stored without the hash Minecraft puts before a tag.

/** A group of item types. */
@JvmInline
@TypewriterType(id = ITEM_TAG_TYPE_ID)
value class ItemTag(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ItemTag>("item tag", "minecraft:logs", ::ItemTag, tag = true)
}

/** A group of block types. */
@JvmInline
@TypewriterType(id = BLOCK_TAG_TYPE_ID)
value class BlockTag(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<BlockTag>("block tag", "minecraft:logs", ::BlockTag, tag = true)
}

/** A group of entity types. */
@JvmInline
@TypewriterType(id = ENTITY_TYPE_TAG_TYPE_ID)
value class EntityTypeTag(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<EntityTypeTag>("entity type tag", "minecraft:undead", ::EntityTypeTag, tag = true)
}

const val ITEM_TAG_TYPE_ID = "01a2ad91d73571b98114a580ed28d002"
const val BLOCK_TAG_TYPE_ID = "01a2ad91d735707d8119517d3b09d4a1"
const val ENTITY_TYPE_TAG_TYPE_ID = "01a2ad91d735715fa186320ad00120f9"
