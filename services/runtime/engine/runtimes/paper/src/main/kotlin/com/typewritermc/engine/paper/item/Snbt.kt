package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.Nbt

/** This tag as commands write it. Every number names its width, so reading it gives the same tag. */
internal fun Nbt.toSnbt(): String = buildString { appendTag(this@toSnbt) }

private fun StringBuilder.appendTag(tag: Nbt) {
    when (tag) {
        is Nbt.Text -> {
            append(tag.value.quoted())
        }

        is Nbt.Items -> {
            appendEach(tag.values, '[', ']') { appendTag(it) }
        }

        is Nbt.Compound -> {
            appendEach(tag.values.entries, '{', '}') { (name, value) ->
                append(name.quoted()).append(':')
                appendTag(value)
            }
        }

        else -> {
            append(tag.number()?.withWidth() ?: tag.array())
        }
    }
}

private fun Number.withWidth(): String =
    when (this) {
        is Byte -> "${this}b"
        is Short -> "${this}s"
        is Long -> "${this}L"
        is Float -> "${this}f"
        is Double -> "${this}d"
        else -> toString()
    }

private fun Nbt.array(): String {
    val kind =
        when (this) {
            is Nbt.Bytes -> 'B'
            is Nbt.Ints -> 'I'
            is Nbt.Longs -> 'L'
            else -> error("Commands have no way to write $this.")
        }
    return elements().joinToString(",", "[$kind;", "]") { it.toSnbt() }
}

private fun <T> StringBuilder.appendEach(
    values: Collection<T>,
    open: Char,
    close: Char,
    write: StringBuilder.(T) -> Unit,
) {
    append(open)
    values.forEachIndexed { place, value ->
        if (place > 0) append(',')
        write(value)
    }
    append(close)
}

private fun String.quoted(): String = '"' + replace("\\", "\\\\").replace("\"", "\\\"") + '"'
