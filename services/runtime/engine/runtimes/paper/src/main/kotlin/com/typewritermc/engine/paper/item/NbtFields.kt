package com.typewritermc.engine.paper.item

import com.typewritermc.engine.minecraft.item.Nbt

// Reads the tags of a component. What a reader does not expect is refused, so a field a later release adds is never lost.

/** The fields of a compound. Reading one takes it out, and whatever is left at the end has no place in the component. */
class NbtFields internal constructor(
    tag: Nbt,
) {
    private val left = LinkedHashMap((tag as? Nbt.Compound ?: refuse("This is not a set of fields.")).values)

    fun <T> required(
        name: String,
        read: (Nbt) -> T,
    ): T = optional(name, read) ?: refuse("The field `$name` is missing.")

    fun <T> optional(
        name: String,
        read: (Nbt) -> T,
    ): T? = left.remove(name)?.let { tag -> at(name) { read(tag) } }

    internal fun has(name: String): Boolean = name in left

    internal fun requireAllRead() {
        if (left.isNotEmpty()) refuse("Typewriter cannot keep ${left.keys.sorted().joinToString { "`$it`" }}.")
    }
}

/** The value [read] makes of the fields of this compound, once it has read every one of them. */
fun <T> Nbt.fields(read: NbtFields.() -> T): T {
    val fields = NbtFields(this)
    return fields.read().also { fields.requireAllRead() }
}

fun Nbt.wholeNumber(): Int =
    when (this) {
        is Nbt.ByteValue -> value.toInt()
        is Nbt.ShortValue -> value.toInt()
        is Nbt.IntValue -> value
        else -> refuse("This is not a whole number.")
    }

fun Nbt.decimal(): Float = (this as? Nbt.FloatValue)?.value ?: refuse("This is not a decimal number.")

fun Nbt.flag(): Boolean =
    when ((this as? Nbt.ByteValue)?.value?.toInt()) {
        0 -> false
        1 -> true
        else -> refuse("This is not a yes or no.")
    }

fun Nbt.string(): String =
    when (this) {
        is Nbt.Text -> value
        is Nbt.Compound -> refuse("This describes its own value instead of naming one.")
        else -> refuse("This is not text.")
    }

/** The number this tag is, in the width it has, or null when it is something else. */
internal fun Nbt.number(): Number? =
    when (this) {
        is Nbt.ByteValue -> value
        is Nbt.ShortValue -> value
        is Nbt.IntValue -> value
        is Nbt.LongValue -> value
        is Nbt.FloatValue -> value
        is Nbt.DoubleValue -> value
        else -> null
    }

/** The elements of a list. The game saves a list of numbers of one width as an array. */
fun Nbt.elements(): List<Nbt> =
    when (this) {
        is Nbt.Items -> values
        is Nbt.Bytes -> values.map(Nbt::ByteValue)
        is Nbt.Ints -> values.map(Nbt::IntValue)
        is Nbt.Longs -> values.map(Nbt::LongValue)
        else -> refuse("This is not a list.")
    }

/** What [read] makes of each element, by its place. */
fun <T> Nbt.each(read: (Nbt) -> T): List<T> = elements().mapIndexed { place, tag -> at(place.toString()) { read(tag) } }

internal fun Boolean.tag(): Nbt = Nbt.ByteValue(if (this) 1 else 0)

/** A compound of [fields], without the ones that are null. */
internal fun compound(vararg fields: Pair<String, Nbt?>): Nbt.Compound =
    Nbt.Compound(fields.mapNotNull { (name, tag) -> tag?.let { name to it } }.toMap())
