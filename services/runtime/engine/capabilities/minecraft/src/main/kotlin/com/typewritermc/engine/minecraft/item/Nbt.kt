package com.typewritermc.engine.minecraft.item

import com.typewritermc.types.TypewriterType

/**
 * One tag of Minecraft's own data format, as plugins and datapacks store on items. Every width and every kind of array
 * is its own case, since the game tells a byte from an int. What the format cannot store is refused here.
 */
@TypewriterType(id = NBT_TYPE_ID)
sealed interface Nbt {
    data class ByteValue(
        val value: Byte,
    ) : Nbt

    data class ShortValue(
        val value: Short,
    ) : Nbt

    data class IntValue(
        val value: Int,
    ) : Nbt

    data class LongValue(
        val value: Long,
    ) : Nbt

    data class FloatValue(
        val value: Float,
    ) : Nbt {
        init {
            require(value.isFinite()) { NOT_FINITE }
        }
    }

    data class DoubleValue(
        val value: Double,
    ) : Nbt {
        init {
            require(value.isFinite()) { NOT_FINITE }
        }
    }

    data class Text(
        val value: String,
    ) : Nbt {
        init {
            value.requireStorable()
        }
    }

    data class Bytes(
        val values: List<Byte>,
    ) : Nbt

    data class Ints(
        val values: List<Int>,
    ) : Nbt

    data class Longs(
        val values: List<Long>,
    ) : Nbt

    data class Items(
        val values: List<Nbt>,
    ) : Nbt

    @kotlinx.serialization.Serializable
    data class Compound(
        val values: Map<String, Nbt>,
    ) : Nbt {
        init {
            values.keys.forEach { it.requireStorable() }
        }
    }
}

/** The tags directly inside this one. */
internal fun Nbt.inside(): Collection<Nbt> =
    when (this) {
        is Nbt.Items -> values
        is Nbt.Compound -> values.values
        else -> emptyList()
    }

/** This tag and every tag below it, one list per level, so a deep value takes no stack. */
internal fun Nbt.levels(): Sequence<List<Nbt>> =
    generateSequence(listOf(this)) { level -> level.flatMap(Nbt::inside).takeIf { it.isNotEmpty() } }

/** How many values this tag holds itself: one, and one for each number of an array. */
internal fun Nbt.weight(): Int =
    1 +
        when (this) {
            is Nbt.Bytes -> values.size
            is Nbt.Ints -> values.size
            is Nbt.Longs -> values.size
            else -> 0
        }

/** Minecraft writes text with its length in two bytes, and silently saves longer text as nothing. */
private fun String.requireStorable() {
    val bytes =
        sumOf { character ->
            when (character) {
                in '\u0001'..'\u007f' -> 1L
                in '\u0000'..'߿' -> 2L
                else -> 3L
            }
        }
    require(bytes <= MAX_TEXT_BYTES) { "Text in a tag can take at most $MAX_TEXT_BYTES bytes, not $bytes." }
}

private const val MAX_TEXT_BYTES = 65_535
private const val NOT_FINITE = "A number in a tag must be finite."

/** Far past what plugins nest, and low enough that items inside items stay within what an authored value can nest. */
const val MAX_NBT_DEPTH = 64

/** Keeps one item's data well within a message. Every tag counts, and so does every number of an array. */
const val MAX_NBT_SIZE = 16_384

const val NBT_TYPE_ID = "01a2ad93a96270dcb93f21826e038cf6"
