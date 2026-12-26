package com.typewritermc.minecraft.schema

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

/** The pinned copy of the part of vanilla-mcdoc that describes item components. */
class Schema private constructor(
    val components: Map<String, SchemaNode>,
    val types: Map<String, SchemaNode>,
    val dispatchers: Map<String, Map<String, SchemaNode>>,
) {
    companion object {
        fun parse(text: String): Schema {
            val root = Json.parseToJsonElement(text).jsonObject
            return Schema(
                components = root.nodes("components"),
                types = root.nodes("types").mapKeys { (path, _) -> path.removePrefix("::") },
                dispatchers = root.getValue("dispatchers").jsonObject.mapValues { (_, cases) -> cases.jsonObject.nodes() },
            )
        }

        private fun JsonObject.nodes(name: String) = getValue(name).jsonObject.nodes()

        private fun JsonObject.nodes(): Map<String, SchemaNode> =
            entries.associate { (key, node) -> key.removePrefix("minecraft:") to SchemaNode(node.jsonObject) }
    }
}

/** One part of the schema. It reads its JSON on demand, since a signature only needs a little of each. */
class SchemaNode(
    private val json: JsonObject,
) {
    val kind: String get() = text("kind") ?: "field"

    /** The attributes by name, each with its plain value: null, a text, or a map. */
    private val attributes: Map<String, JsonElement?> by lazy {
        (json["attributes"] as? JsonArray).orEmpty().associate { attribute ->
            attribute.jsonObject
                .getValue("name")
                .jsonPrimitive.content to attribute.jsonObject["value"]?.takeUnless { it is JsonNull }
        }
    }

    val span: Span by lazy { Span(release("since"), release("until")) }
    val isOptional: Boolean get() = json["optional"]?.jsonPrimitive?.boolean == true

    fun has(attribute: String): Boolean = attribute in attributes

    fun text(name: String): String? = (json[name] as? JsonPrimitive)?.contentOrNull

    fun node(name: String): SchemaNode = SchemaNode(json.getValue(name).jsonObject)

    fun nodeOrNull(name: String): SchemaNode? = (json[name] as? JsonObject)?.let(::SchemaNode)

    fun nodes(name: String): List<SchemaNode> = json.getValue(name).jsonArray.map { SchemaNode(it.jsonObject) }

    /** The text in a literal, or the value of one entry of an enum. */
    fun literal(): String =
        when (val value = json.getValue("value")) {
            is JsonObject -> value.getValue("value").jsonPrimitive.content
            else -> value.jsonPrimitive.content
        }

    /** The registry this key is from and whether it may be a tag, or null when it is any key. */
    fun registry(): Registry? {
        val value = attributes["id"] ?: return null
        value.plainText()?.let { return Registry(it, tags = null) }
        val fields = value.jsonObject.getValue("values").jsonObject
        return Registry(checkNotNull(fields.getValue("registry").plainText()), fields["tags"]?.plainText())
    }

    fun range(isLength: Boolean): String {
        val range = (json["valueRange"] ?: json["lengthRange"]) as? JsonObject ?: return ""
        val least = range["min"]?.jsonPrimitive?.contentOrNull?.withoutDecimals()
        val most = range["max"]?.jsonPrimitive?.contentOrNull?.withoutDecimals()
        val excludesLeast = range.getValue("kind").jsonPrimitive.int and EXCLUDES_LEAST != 0
        return Range(least.takeUnless { isLength && it == "0" }, most, excludesLeast).toString()
    }

    private fun release(attribute: String): Release? = attributes[attribute]?.plainText()?.let(Release::parse)

    private fun JsonElement.plainText(): String? {
        val literal = jsonObject["value"] as? JsonObject ?: return null
        return (literal["value"] as? JsonPrimitive)?.contentOrNull
    }

    private companion object {
        const val EXCLUDES_LEAST = 2
    }
}

data class Registry(
    val name: String,
    val tags: String?,
)

private fun String.withoutDecimals(): String = removeSuffix(".0")

/** The components a release has, by release, in order. */
fun parseReleases(text: String): Map<Release, Set<String>> {
    val known = mutableSetOf<String>()
    return Json
        .parseToJsonElement(text)
        .jsonObject
        .getValue("releases")
        .jsonArray
        .associate { entry ->
            known += entry.jsonObject.names("added")
            known -= entry.jsonObject.names("removed")
            Release.parse(
                entry.jsonObject
                    .getValue("release")
                    .jsonPrimitive.content,
            ) to known.toSet()
        }
}

private fun JsonObject.names(field: String): Set<String> =
    getValue(field)
        .jsonArray
        .mapTo(mutableSetOf()) { it.jsonPrimitive.content }
