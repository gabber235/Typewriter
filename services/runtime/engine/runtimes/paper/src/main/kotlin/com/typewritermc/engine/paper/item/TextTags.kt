package com.typewritermc.engine.paper.item

import com.google.gson.JsonArray
import com.google.gson.JsonElement
import com.google.gson.JsonObject
import com.google.gson.JsonParseException
import com.google.gson.JsonParser
import com.google.gson.JsonPrimitive
import com.google.gson.stream.JsonReader
import com.google.gson.stream.JsonToken
import com.typewritermc.engine.minecraft.item.GameVersion
import com.typewritermc.engine.minecraft.item.Nbt
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.paper.text.CopiedText
import com.typewritermc.engine.paper.text.meaning
import com.typewritermc.engine.paper.text.toComponent
import com.typewritermc.engine.paper.text.toRichText
import net.kyori.adventure.text.serializer.gson.GsonComponentSerializer
import net.kyori.adventure.text.serializer.json.JSONOptions
import java.io.IOException
import java.io.StringReader

/**
 * Rich text as a release stores it on an item: as tags from [TAGGED_TEXT_RELEASE] on, and as JSON in a string before.
 * Adventure drops a field it does not know without a word, so only fields it reads get through to it.
 */
internal class TextTags(
    version: GameVersion,
    dataVersion: Int,
) {
    private val tagged = version >= TAGGED_TEXT_RELEASE
    private val json = GsonComponentSerializer.builder().options(JSONOptions.byDataVersion().at(dataVersion)).build()

    fun read(tag: Nbt): RichText {
        val copied =
            try {
                val written = if (tagged) tag.toJson() else tag.string().toJson()
                written.requireReadable()
                json.deserializeFromTree(written).toRichText()
            } catch (broken: JsonParseException) {
                refuse(NOT_TEXT, broken)
            } catch (broken: IOException) {
                refuse(NOT_TEXT, broken)
            }
        return when (copied) {
            is CopiedText.Exact -> copied.text
            is CopiedText.Refused -> refuse(copied.reason)
        }
    }

    /** The one way this release writes [text], so equal texts have equal tags. */
    fun write(text: RichText): Nbt {
        val written = json.serializeToTree(text.toComponent().meaning())
        written.requireReadable()
        return if (tagged) written.toNbt() else Nbt.Text(written.toString())
    }
}

private fun JsonElement.requireReadable() {
    when (this) {
        is JsonArray -> forEach { it.requireReadable() }
        is JsonObject -> requireReadableText()
        else -> Unit
    }
}

private fun JsonObject.requireReadableText() {
    requireOnly(if (has("translate")) TEXT_FIELDS + "fallback" else TEXT_FIELDS)
    for (name in TEXTS_INSIDE) get(name)?.requireReadable()
    for (name in CLICKS) objectAt(name)?.requireReadableClick()
    for (name in HOVERS) objectAt(name)?.requireReadableHover()
}

private fun JsonObject.requireReadableClick() {
    val action = get("action")?.asString
    if (action !in CLICK_ACTIONS) refuse("Typewriter cannot keep the click `$action`.")
    requireOnly(CLICK_FIELDS)
}

private fun JsonObject.requireReadableHover() {
    when (val action = get("action")?.asString) {
        "show_text" -> {
            requireOnly(setOf("action", "value", "contents"))
            get("value")?.requireReadable()
            get("contents")?.requireReadable()
        }

        // The components of a shown item would pass through JSON, which forgets the width of their numbers.
        "show_item" -> {
            requireOnly(setOf("action", "contents", "id", "count"))
            objectAt("contents")?.requireOnly(setOf("id", "count"))
        }

        "show_entity" -> {
            requireOnly(setOf("action", "contents") + SHOWN_ENTITY)
            objectAt("contents")?.requireOnly(SHOWN_ENTITY)
            (objectAt("contents") ?: this).get("name")?.requireReadable()
        }

        else -> {
            refuse("Typewriter cannot keep the hover `$action`.")
        }
    }
}

private fun JsonObject.objectAt(name: String): JsonObject? = get(name) as? JsonObject

private fun JsonObject.requireOnly(fields: Set<String>) {
    val other = keySet() - fields
    if (other.isNotEmpty()) refuse("Typewriter cannot keep ${other.sorted().joinToString { "`$it`" }} of a text.")
}

private fun Nbt.toJson(name: String? = null): JsonElement {
    val number = number()
    return when {
        number is Byte && name in FLAGS -> JsonPrimitive(number.toInt() != 0)
        number != null -> JsonPrimitive(number)
        this is Nbt.Text -> JsonPrimitive(value)
        this is Nbt.Compound -> toJsonObject()
        else -> JsonArray().also { json -> elements().forEach { json.add(it.toJson()) } }
    }
}

private fun Nbt.Compound.toJsonObject(): JsonObject =
    JsonObject().also { json -> values.forEach { (field, tag) -> json.add(field, tag.toJson(field)) } }

/** Reads this JSON once it is certain that nothing reading it after this can run out of stack. */
private fun String.toJson(): JsonElement {
    JsonReader(StringReader(this)).use { it.requireShallow() }
    return JsonParser.parseString(this)
}

private fun JsonReader.requireShallow() {
    // As forgiving as the parser, so both see the same nesting.
    isLenient = true
    var depth = 0
    while (peek() != JsonToken.END_DOCUMENT) {
        when (peek()) {
            JsonToken.BEGIN_ARRAY -> {
                beginArray()
                depth++
            }

            JsonToken.BEGIN_OBJECT -> {
                beginObject()
                depth++
            }

            JsonToken.END_ARRAY -> {
                endArray()
                depth--
            }

            JsonToken.END_OBJECT -> {
                endObject()
                depth--
            }

            else -> {
                skipValue()
            }
        }
        if (depth > MAX_SAVED_DEPTH) refuse("This text is nested too deep.")
    }
}

private fun JsonElement.toNbt(): Nbt =
    when (this) {
        is JsonObject -> Nbt.Compound(entrySet().associate { (name, value) -> name to value.toNbt() })
        is JsonArray -> Nbt.Items(map { it.toNbt() })
        is JsonPrimitive -> scalar()
        else -> refuse("A text cannot hold nothing.")
    }

private fun JsonPrimitive.scalar(): Nbt =
    when {
        isBoolean -> asBoolean.tag()
        isString -> Nbt.Text(asString)
        else -> asNumber.tag()
    }

private fun Number.tag(): Nbt =
    when (this) {
        is Float -> Nbt.FloatValue(this)
        is Double -> Nbt.DoubleValue(this)
        is Long -> Nbt.LongValue(this)
        else -> Nbt.IntValue(toInt())
    }

private const val NOT_TEXT = "This is not text the game can show."
private val FLAGS = setOf("bold", "italic", "underlined", "strikethrough", "obfuscated", "interpret")
private val CLICKS = setOf("click_event", "clickEvent")
private val HOVERS = setOf("hover_event", "hoverEvent")
private val TEXTS_INSIDE = setOf("extra", "with", "separator")
private val TEXT_FIELDS =
    setOf("type", "text", "translate", "score", "selector", "keybind", "nbt", "block", "entity", "storage", "source") +
        setOf("color", "shadow_color", "font", "insertion", "object", "sprite", "atlas") +
        FLAGS + CLICKS + HOVERS + TEXTS_INSIDE
private val CLICK_ACTIONS = setOf("open_url", "run_command", "suggest_command", "change_page", "copy_to_clipboard")
private val CLICK_FIELDS = setOf("action", "value", "url", "command", "page")
private val SHOWN_ENTITY = setOf("id", "type", "uuid", "name")
