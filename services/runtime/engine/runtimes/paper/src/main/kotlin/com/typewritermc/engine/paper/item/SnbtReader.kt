package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.MAX_NBT_DEPTH
import com.typewritermc.engine.minecraft.item.Nbt

/**
 * The tag [text] writes in the form of commands. It reads what the game itself writes, where every number names its width
 * and every text has quotes, and refuses the shorter forms only people write.
 */
internal fun parseSnbt(text: String): Nbt = SnbtReader(text).read()

private class SnbtReader(
    private val text: String,
) {
    private var next = 0

    fun read(): Nbt = value(depth = 0).also { if (peek() != null) broken() }

    private fun value(depth: Int): Nbt {
        if (depth > MAX_NBT_DEPTH) refuse("This data nests more than $MAX_NBT_DEPTH deep.")
        return when (peek()) {
            '{' -> compound(depth)
            '[' -> if (text.getOrNull(next + 2) == ';') array() else Nbt.Items(each('[', ']') { value(depth + 1) })
            '"', '\'' -> Nbt.Text(quoted())
            else -> number(word())
        }
    }

    private fun compound(depth: Int): Nbt.Compound {
        val fields =
            each('{', '}') {
                val name = if (peek() in QUOTES) quoted() else word()
                expect(':')
                name to value(depth + 1)
            }
        return Nbt.Compound(fields.toMap())
    }

    private fun array(): Nbt {
        val kind = text[next + 1]
        next += 2
        val values = each(';', ']') { number(word()) }
        return when (kind) {
            'B' -> Nbt.Bytes(values.map { (it as? Nbt.ByteValue ?: broken()).value })
            'I' -> Nbt.Ints(values.map { (it as? Nbt.IntValue ?: broken()).value })
            'L' -> Nbt.Longs(values.map { (it as? Nbt.LongValue ?: broken()).value })
            else -> broken()
        }
    }

    private fun <T> each(
        open: Char,
        close: Char,
        read: () -> T,
    ): List<T> {
        expect(open)
        val values = mutableListOf<T>()
        while (peek() != close) {
            if (values.isNotEmpty()) expect(',')
            values += read()
        }
        expect(close)
        return values
    }

    private fun number(word: String): Nbt {
        val withWidth = WIDTHS[word.last().lowercaseChar()]
        val number = if (withWidth == null) word.toIntOrNull()?.let(Nbt::IntValue) else withWidth(word.dropLast(1))
        return number ?: refuse("This data has `$word` where a number or a text in quotes belongs.")
    }

    private fun word(): String {
        val start = next
        while (text.getOrNull(next)?.let { it.isLetterOrDigit() || it in "._+-" } == true) next++
        if (next == start) broken()
        return text.substring(start, next)
    }

    private fun quoted(): String {
        val quote = text[next++]
        return buildString {
            while (true) {
                when (val character = take()) {
                    quote -> break
                    '\\' -> append(escaped())
                    else -> append(character)
                }
            }
        }
    }

    private fun escaped(): Char =
        when (val character = take()) {
            '\\', '"', '\'' -> character
            'x' -> (take().digit() * HEX + take().digit()).toChar()
            else -> ESCAPES[character] ?: broken()
        }

    private fun Char.digit(): Int = digitToIntOrNull(HEX) ?: broken()

    private fun take(): Char = text.getOrNull(next++) ?: broken()

    /** The next character that is no space, or null at the end. */
    private fun peek(): Char? {
        while (text.getOrNull(next) == ' ') next++
        return text.getOrNull(next)
    }

    private fun expect(character: Char) {
        if (peek() != character) broken()
        next++
    }

    private fun broken(): Nothing = refuse("This data breaks off or goes wrong at character ${minOf(next, text.length) + 1}.")

    private companion object {
        const val HEX = 16
        val QUOTES = setOf('"', '\'')
        val WIDTHS =
            mapOf<Char, (String) -> Nbt?>(
                'b' to { it.toByteOrNull()?.let(Nbt::ByteValue) },
                's' to { it.toShortOrNull()?.let(Nbt::ShortValue) },
                'l' to { it.toLongOrNull()?.let(Nbt::LongValue) },
                'f' to { it.toFloatOrNull()?.let(Nbt::FloatValue) },
                'd' to { it.toDoubleOrNull()?.let(Nbt::DoubleValue) },
            )
        val ESCAPES = mapOf('n' to '\n', 't' to '\t', 'r' to '\r', 'b' to '\b', 'f' to '\u000C', 's' to ' ')
    }
}
