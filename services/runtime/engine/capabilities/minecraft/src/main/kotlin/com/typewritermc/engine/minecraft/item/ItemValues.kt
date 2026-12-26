package com.typewritermc.engine.minecraft.item

import com.typewritermc.engine.minecraft.key.BlockEntityType
import com.typewritermc.engine.minecraft.key.EntityType
import com.typewritermc.types.TypewriterType
import java.util.UUID

// Values inside components that the pinned schema leaves open or that have a better form than their fields.

/**
 * An entity as Minecraft [savedIn] saves it: its [type] and all its [data]. The fields differ per kind of entity and per
 * release, so only that release reads them as they were meant.
 */
@TypewriterType(id = SAVED_ENTITY_TYPE_ID)
data class SavedEntity(
    val type: EntityType,
    val data: Nbt.Compound,
    val savedIn: GameVersion,
) {
    init {
        data.requireKeepable()
        data.requireNoType()
    }
}

/** The block entity of a block, such as the lines on a sign, as Minecraft [savedIn] saves it. */
@TypewriterType(id = SAVED_BLOCK_ENTITY_TYPE_ID)
data class SavedBlockEntity(
    val type: BlockEntityType,
    val data: Nbt.Compound,
    val savedIn: GameVersion,
) {
    init {
        data.requireKeepable()
        data.requireNoType()
    }
}

/** Data as Minecraft [savedIn] saves it, whose kind follows from where it is. */
@TypewriterType(id = SAVED_DATA_TYPE_ID)
data class SavedData(
    val data: Nbt.Compound,
    val savedIn: GameVersion,
) {
    init {
        data.requireKeepable()
    }
}

private fun Nbt.Compound.requireNoType() = require("id" !in values) { "The type has a field of its own, so the data cannot have an `id`." }

internal fun SavedEntity.limits(version: GameVersion): List<String> = data.limits(savedIn, version)

internal fun SavedBlockEntity.limits(version: GameVersion): List<String> = data.limits(savedIn, version)

internal fun SavedData.limits(version: GameVersion): List<String> = data.limits(savedIn, version)

/** Data without any field means the same everywhere. */
private fun Nbt.Compound.limits(
    savedIn: GameVersion,
    version: GameVersion,
): List<String> {
    if (savedIn == version || values.isEmpty()) return emptyList()
    return listOf("Its data was saved in Minecraft $savedIn, and Minecraft $version may read it differently.")
}

/** The account of a player, by its id in the usual spelling with dashes. */
@JvmInline
@TypewriterType(id = ACCOUNT_ID_TYPE_ID)
value class AccountId(
    val id: String,
) {
    init {
        require(ACCOUNT.matches(id)) { "`$id` is not the id of an account, such as `069a79f4-44e9-4726-a5be-fca90e38aaf5`." }
    }

    companion object {
        private val ACCOUNT = Regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}")

        fun of(id: UUID): AccountId = AccountId(id.toString())
    }
}

/** Whole numbers from [min] up to and including [max]. A missing end has no limit. */
@TypewriterType(id = WHOLE_RANGE_TYPE_ID)
data class WholeRange(
    val min: Int? = null,
    val max: Int? = null,
) {
    init {
        require(min == null || max == null || min <= max) { "A range cannot go from $min down to $max." }
    }
}

/** Numbers from [min] up to and including [max]. A missing end has no limit. */
@TypewriterType(id = DECIMAL_RANGE_TYPE_ID)
data class DecimalRange(
    val min: Double? = null,
    val max: Double? = null,
) {
    init {
        min?.requireFinite("lowest number")
        max?.requireFinite("highest number")
        require(min == null || max == null || min <= max) { "A range cannot go from $min down to $max." }
    }
}

const val SAVED_ENTITY_TYPE_ID = "01a2ae5c66e972b78ae28a23d4ca31c1"
const val SAVED_BLOCK_ENTITY_TYPE_ID = "01a2ae5ca1e576c4867bf3e603b1278f"
const val SAVED_DATA_TYPE_ID = "01a2ae5c93317b3982288779d9532ef5"
const val ACCOUNT_ID_TYPE_ID = "01a2ae5cc3257b0f85ef4367f2ecb827"
const val WHOLE_RANGE_TYPE_ID = "01a2ae5cec747d70898d9596ffd22357"
const val DECIMAL_RANGE_TYPE_ID = "01a2ae5cf4c57ca68f72d3e14a977f45"
