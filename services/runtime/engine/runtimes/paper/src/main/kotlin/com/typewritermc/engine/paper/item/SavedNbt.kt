package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.MAX_ITEM_NESTING
import com.typewritermc.engine.minecraft.item.MAX_NBT_DEPTH
import com.typewritermc.engine.minecraft.item.MAX_NBT_SIZE
import com.typewritermc.engine.minecraft.item.Nbt
import java.io.ByteArrayInputStream
import java.io.DataInputStream
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.util.zip.GZIPInputStream

/** The release that stores text as tags instead of JSON, hides tooltip lines in one place, and lets a list mix tags. */
internal val TAGGED_TEXT_RELEASE = GameVersion(1, 21, 5)

/**
 * Reads the bytes a server saves a stack as. The game's data format has no tag for a list of mixed tags, so from
 * [TAGGED_TEXT_RELEASE] on it saves each odd one in a compound under an empty name. Older releases mean such a compound
 * as it is.
 *
 * Another plugin decides what a stack holds, so nothing is read or set aside past [MAX_SAVED_DEPTH], [MAX_SAVED_VALUES] and
 * [MAX_SAVED_BYTES]. Those refuse the whole stack.
 */
internal class SavedNbt(
    version: GameVersion,
) {
    private val mixesLists = version >= TAGGED_TEXT_RELEASE

    fun read(bytes: ByteArray): Nbt.Compound =
        try {
            val unpacked = GZIPInputStream(ByteArrayInputStream(bytes)).buffered()
            DataInputStream(LimitedInput(unpacked)).use { StackReader(it, mixesLists).read() }
        } catch (unreadable: UnreadableStack) {
            refuse(unreadable.message, unreadable)
        } catch (refusal: Unfaithful) {
            throw Unfaithful(refusal.problems.map { it.copy(path = it.path - "components") }, refusal)
        }
}

/** Reads one stack from [input], and counts what it holds. */
private class StackReader(
    private val input: DataInputStream,
    private val mixesLists: Boolean,
) {
    private var valuesLeft = MAX_SAVED_VALUES

    fun read(): Nbt.Compound {
        if (input.readByte().toInt() != COMPOUND) throw UnreadableStack(BROKEN)
        input.readUTF()
        return compound(depth = 1)
    }

    private fun tag(
        kind: Int,
        depth: Int,
    ): Nbt {
        if (depth > MAX_SAVED_DEPTH) throw UnreadableStack("This item nests its data more than $MAX_SAVED_DEPTH deep.")
        return when (kind) {
            in BYTE..DOUBLE -> number(kind)
            TEXT -> Nbt.Text(input.readUTF())
            LIST -> list(depth)
            COMPOUND -> compound(depth)
            else -> array(kind)
        }
    }

    private fun number(kind: Int): Nbt =
        when (kind) {
            BYTE -> Nbt.ByteValue(input.readByte())
            SHORT -> Nbt.ShortValue(input.readShort())
            INT -> Nbt.IntValue(input.readInt())
            LONG -> Nbt.LongValue(input.readLong())
            FLOAT -> Nbt.FloatValue(input.readFloat())
            else -> Nbt.DoubleValue(input.readDouble())
        }

    private fun array(kind: Int): Nbt =
        when (kind) {
            BYTES -> Nbt.Bytes(List(length()) { input.readByte() })
            INTS -> Nbt.Ints(List(length()) { input.readInt() })
            LONGS -> Nbt.Longs(List(length()) { input.readLong() })
            else -> throw UnreadableStack(BROKEN)
        }

    private fun compound(depth: Int): Nbt.Compound {
        val values = LinkedHashMap<String, Nbt>()
        while (true) {
            val kind = input.readByte().toInt()
            if (kind == END) return Nbt.Compound(values)
            count(1)
            val name = input.readUTF()
            values[name] = at(name) { tag(kind, depth + 1) }
        }
    }

    private fun list(depth: Int): Nbt.Items {
        val kind = input.readByte().toInt()
        val values = List(length()) { place -> at(place.toString()) { tag(kind, depth + 1) } }
        return Nbt.Items(if (mixesLists) values.map { it.unwrapped() } else values)
    }

    /** The length of what follows, once it is certain that this stack may hold that many. */
    private fun length(): Int = input.readInt().also(::count)

    private fun count(values: Int) {
        if (values < 0) throw UnreadableStack(BROKEN)
        if (values > valuesLeft) throw UnreadableStack("This item holds more than $MAX_SAVED_VALUES values.")
        valuesLeft -= values
    }

    private fun Nbt.unwrapped(): Nbt {
        val values = (this as? Nbt.Compound)?.values ?: return this
        return values[""]?.takeIf { values.size == 1 } ?: this
    }

    private companion object {
        const val BROKEN = "The saved data of this item is broken."
        const val END = 0
        const val BYTE = 1
        const val SHORT = 2
        const val INT = 3
        const val LONG = 4
        const val FLOAT = 5
        const val DOUBLE = 6
        const val BYTES = 7
        const val TEXT = 8
        const val LIST = 9
        const val COMPOUND = 10
        const val INTS = 11
        const val LONGS = 12
    }
}

/** Stops after [MAX_SAVED_BYTES], since a few saved bytes can unpack to far more. */
private class LimitedInput(
    source: InputStream,
) : FilterInputStream(source) {
    private var left = MAX_SAVED_BYTES

    override fun read(): Int = super.read().also { if (it >= 0) count(1) }

    override fun read(
        into: ByteArray,
        offset: Int,
        length: Int,
    ): Int = super.read(into, offset, length).also { if (it > 0) count(it) }

    private fun count(bytes: Int) {
        left -= bytes
        if (left < 0) throw UnreadableStack("This item holds more than $MAX_SAVED_BYTES bytes of data.")
    }
}

/** Ends reading a stack as a whole, so its refusal names no place inside it. */
private class UnreadableStack(
    override val message: String,
) : IOException(message)

/** Room for [MAX_ITEM_NESTING] items inside each other, at four tags each, with custom data of [MAX_NBT_DEPTH] in the last. */
internal const val MAX_SAVED_DEPTH = 4 * MAX_ITEM_NESTING + MAX_NBT_DEPTH

/** Room for a full container of items with a lot of custom data each. Every tag counts, and so does every number of an array. */
internal const val MAX_SAVED_VALUES = 16 * MAX_NBT_SIZE

internal const val MAX_SAVED_BYTES = 2 * 1024 * 1024
