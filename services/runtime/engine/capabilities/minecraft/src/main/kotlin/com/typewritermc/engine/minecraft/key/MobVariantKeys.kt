package com.typewritermc.engine.minecraft.key

import com.typewritermc.types.TypewriterType

// Each mob has its own registry of looks and sounds, so each is its own type.

/** The look of a cat. */
@JvmInline
@TypewriterType(id = CAT_VARIANT_TYPE_ID)
value class CatVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<CatVariant>("cat variant", "minecraft:tabby", ::CatVariant)
}

/** The look of a chicken. */
@JvmInline
@TypewriterType(id = CHICKEN_VARIANT_TYPE_ID)
value class ChickenVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ChickenVariant>("chicken variant", "minecraft:temperate", ::ChickenVariant)
}

/** The look of a cow. */
@JvmInline
@TypewriterType(id = COW_VARIANT_TYPE_ID)
value class CowVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<CowVariant>("cow variant", "minecraft:temperate", ::CowVariant)
}

/** The look of a frog. */
@JvmInline
@TypewriterType(id = FROG_VARIANT_TYPE_ID)
value class FrogVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<FrogVariant>("frog variant", "minecraft:warm", ::FrogVariant)
}

/** The look of a pig. */
@JvmInline
@TypewriterType(id = PIG_VARIANT_TYPE_ID)
value class PigVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<PigVariant>("pig variant", "minecraft:temperate", ::PigVariant)
}

/** The look of a wolf. */
@JvmInline
@TypewriterType(id = WOLF_VARIANT_TYPE_ID)
value class WolfVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<WolfVariant>("wolf variant", "minecraft:pale", ::WolfVariant)
}

/** The look of a zombie nautilus. */
@JvmInline
@TypewriterType(id = ZOMBIE_NAUTILUS_VARIANT_TYPE_ID)
value class ZombieNautilusVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ZombieNautilusVariant>("zombie nautilus variant", "minecraft:temperate", ::ZombieNautilusVariant)
}

/** The voice of a cat. */
@JvmInline
@TypewriterType(id = CAT_SOUND_VARIANT_TYPE_ID)
value class CatSoundVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<CatSoundVariant>("cat sound variant", "minecraft:classic", ::CatSoundVariant)
}

/** The voice of a chicken. */
@JvmInline
@TypewriterType(id = CHICKEN_SOUND_VARIANT_TYPE_ID)
value class ChickenSoundVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<ChickenSoundVariant>("chicken sound variant", "minecraft:classic", ::ChickenSoundVariant)
}

/** The voice of a cow. */
@JvmInline
@TypewriterType(id = COW_SOUND_VARIANT_TYPE_ID)
value class CowSoundVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<CowSoundVariant>("cow sound variant", "minecraft:classic", ::CowSoundVariant)
}

/** The voice of a pig. */
@JvmInline
@TypewriterType(id = PIG_SOUND_VARIANT_TYPE_ID)
value class PigSoundVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<PigSoundVariant>("pig sound variant", "minecraft:classic", ::PigSoundVariant)
}

/** The voice of a wolf. */
@JvmInline
@TypewriterType(id = WOLF_SOUND_VARIANT_TYPE_ID)
value class WolfSoundVariant(
    val key: String,
) {
    init {
        requireFull(key)
    }

    companion object : KeyKind<WolfSoundVariant>("wolf sound variant", "minecraft:classic", ::WolfSoundVariant)
}

const val CAT_VARIANT_TYPE_ID = "01a2ad91d73570c4afb558330ee1c090"
const val CHICKEN_VARIANT_TYPE_ID = "01a2ad91d7357f60905176e0ed72fa66"
const val COW_VARIANT_TYPE_ID = "01a2ad91d7357caca36bf2d5a7b8c199"
const val FROG_VARIANT_TYPE_ID = "01a2ad91d73578dbbbe604654562ca47"
const val PIG_VARIANT_TYPE_ID = "01a2ad91d7357c5b9c5448a5f5610a92"
const val WOLF_VARIANT_TYPE_ID = "01a2ad91d73577fea7332698e84a0416"
const val ZOMBIE_NAUTILUS_VARIANT_TYPE_ID = "01a2ad91d7357da79796e17d467ca644"
const val CAT_SOUND_VARIANT_TYPE_ID = "01a2ad91d7357d439bc3d32fff2fc609"
const val CHICKEN_SOUND_VARIANT_TYPE_ID = "01a2ad91d73572d1a6d73d1cb4efb2cf"
const val COW_SOUND_VARIANT_TYPE_ID = "01a2ad91d735711ba8f2f1114aab0e1b"
const val PIG_SOUND_VARIANT_TYPE_ID = "01a2ad91d73577a589b258e3aab03bc7"
const val WOLF_SOUND_VARIANT_TYPE_ID = "01a2ad91d735791aad0752b7039da8b1"
