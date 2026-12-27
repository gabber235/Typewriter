package com.typewritermc.engine.minecraft.key

import com.typewritermc.types.TypewriterType

// Keys a resource pack or a plugin can add without the server knowing them, so an unknown one may still be right.

/** A sound. */
@JvmInline
@TypewriterType(id = SOUND_EVENT_TYPE_ID)
value class SoundEvent(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<SoundEvent>("sound event", "minecraft:entity.cat.purr", ::SoundEvent, open = true)
}

/** A font of a resource pack. */
@JvmInline
@TypewriterType(id = FONT_TYPE_ID)
value class Font(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<Font>("font", "minecraft:default", ::Font, open = true)
}

/** The model an item is drawn with. */
@JvmInline
@TypewriterType(id = ITEM_MODEL_TYPE_ID)
value class ItemModel(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ItemModel>("item model", "minecraft:diamond_sword", ::ItemModel, open = true)
}

/** How a waypoint looks on the locator bar. */
@JvmInline
@TypewriterType(id = WAYPOINT_STYLE_TYPE_ID)
value class WaypointStyle(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<WaypointStyle>("waypoint style", "minecraft:default", ::WaypointStyle, open = true)
}

/** A name of no registry, such as the group items share a cooldown in. */
@JvmInline
@TypewriterType(id = NAMESPACED_KEY_TYPE_ID)
value class NamespacedKey(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<NamespacedKey>("namespaced", "minecraft:some_key", ::NamespacedKey, open = true)
}

const val SOUND_EVENT_TYPE_ID = "01a2ad91d7357251ae4fcd9393db6b87"
const val FONT_TYPE_ID = "01a2ad91d73578b0b2739b904535f1a0"
const val ITEM_MODEL_TYPE_ID = "01a2ad91d7357d20a7e15c71ce0eb917"
const val WAYPOINT_STYLE_TYPE_ID = "01a2ad91d735719fa5c74215d46e228c"
const val NAMESPACED_KEY_TYPE_ID = "01a2ad91d7357868b6ee18967f6eb2f7"
