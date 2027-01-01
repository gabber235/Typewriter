package com.typewritermc.realm.storage

import com.typewritermc.services.libs.utils.sha256Hex
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonPrimitive

// The JSON of a DataValue gives every value inside it the whole use of its type, and every item an ID. A list of a thousand
// blocks says what a block is a thousand times. What is stored says each type once and points to it by number, and leaves out
// an ID that only counts where the item is.

private const val RECORD = 12
private const val NAMED = 13
private const val LIST = 14
private const val SET = 15
private const val MAP = 16

/** This JSON of a DataValue as it is stored: the types in it, and the value that points to those. */
internal fun JsonElement.packed(): JsonElement {
    val types = LinkedHashMap<JsonElement, Int>()
    val value = Packing(types).value(this)
    return JsonArray(listOf(JsonArray(types.keys.toList()), value))
}

/** What [packed] made this of. */
internal fun JsonElement.unpacked(): JsonElement {
    val (types, value) = jsonArray
    return Unpacking(types.jsonArray).value(value)
}

/** Says whether two values are the same one without holding either. It has one length, however long this is. */
internal fun JsonElement.mark(): String = toString().sha256Hex()

/** Walks the JSON of a DataValue. Whatever is in there beside other values stays as it is. */
private abstract class ValueForm {
    abstract fun named(named: JsonArray): JsonElement

    abstract fun item(
        item: JsonElement,
        position: Int,
    ): JsonElement

    fun value(value: JsonElement): JsonElement {
        val parts = value as? JsonArray ?: return value
        val content = parts.getOrNull(1) ?: return value
        return when (parts.kind) {
            NAMED -> named(parts)
            RECORD -> JsonArray(listOf(parts[0], content.rows { field, _ -> field.changed(1, ::value) }))
            LIST, SET, MAP -> JsonArray(listOf(parts[0], content.rows(::item)))
            else -> value
        }
    }

    private fun JsonElement.rows(change: (JsonElement, Int) -> JsonElement): JsonElement =
        changed(0) { rows -> JsonArray(rows.jsonArray.mapIndexed { position, row -> change(row, position) }) }

    /** The struct this is with its fields from [first] on as [change] makes them. Fields at its end that are empty are left out. */
    protected fun JsonElement.changed(
        first: Int,
        change: (JsonElement) -> JsonElement,
    ): JsonElement = JsonArray(jsonArray.mapIndexed { index, field -> if (index < first) field else change(field) })
}

private class Packing(
    private val types: MutableMap<JsonElement, Int>,
) : ValueForm() {
    override fun named(named: JsonArray): JsonElement {
        val use = named[1].jsonArray
        val type = use.firstOrNull() ?: return named
        val number = JsonPrimitive(types.getOrPut(type) { types.size })
        return JsonArray(listOf(named[0], number) + use.drop(1).map(::value))
    }

    override fun item(
        item: JsonElement,
        position: Int,
    ): JsonElement {
        val parts = item.changed(1, ::value).jsonArray
        // Without any of its values, an item would read as nothing at all.
        return if (parts.size > 1 && parts[0] == countedId(position)) JsonArray(listOf(COUNTED) + parts.drop(1)) else parts
    }
}

private class Unpacking(
    private val types: JsonArray,
) : ValueForm() {
    override fun named(named: JsonArray): JsonElement {
        val number = named[1] as? JsonPrimitive ?: return named
        return JsonArray(listOf(named[0], JsonArray(listOf(types[number.int]) + named.drop(2).map(::value))))
    }

    override fun item(
        item: JsonElement,
        position: Int,
    ): JsonElement {
        val parts = item.changed(1, ::value).jsonArray
        return if (parts.firstOrNull() == COUNTED) JsonArray(listOf(countedId(position)) + parts.drop(1)) else parts
    }
}

/** What stands for an ID that only counts. */
private val COUNTED = JsonPrimitive(0)

/** The ID an item gets when its list comes from code, as JSON. */
private fun countedId(position: Int): JsonElement = JsonArray(listOf(JsonPrimitive("native:$position")))

private val JsonArray.kind: Int? get() = (first() as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toIntOrNull()
