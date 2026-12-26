package com.typewritermc.minecraft.schema

/** Stands for something a release does not have. */
internal const val NONE = "none"

/** Stands for a part the schema leaves to the game's data, such as the properties of one block. */
private const val UNKNOWN = "unknown"

/**
 * Writes parts of the schema in one normal form, so two shapes are the same exactly when their texts are. Types the shapes
 * file describes stay names, and are compared on their own.
 */
internal class SchemaSignatures(
    private val schema: Schema,
    private val shapes: Shapes,
    private val release: Release,
) {
    fun of(node: SchemaNode): String = if (release in node.span) write(node, emptyMap()) else NONE

    /** The type at [path] itself instead of its name. */
    fun inside(path: String): String = of(schema.types.getValue(path))

    private fun write(
        node: SchemaNode,
        bound: Map<String, String>,
    ): String =
        when (node.kind) {
            "reference" -> reference(checkNotNull(node.text("path")).removePrefix("::"), bound)
            "concrete" -> concrete(node, bound)
            "union" -> union(node, bound)
            "list" -> "[${write(node.node("item"), bound)}]${node.range(isLength = true)}"
            "struct" -> compound(fields(node, bound))
            "enum" -> enumOf(node.nodes("values").filter { release in it.span }.map(SchemaNode::literal))
            "string" -> string(node)
            "literal" -> node.literal()
            "dispatcher", "indexed" -> UNKNOWN
            else -> number(node)
        }

    private fun reference(
        path: String,
        bound: Map<String, String>,
    ): String =
        bound[path]
            ?: shapes.aliases[path]
            ?: shapes.byPath[path]?.name
            ?: of(schema.types[path] ?: error("The pinned schema has no `$path`."))

    private fun concrete(
        node: SchemaNode,
        bound: Map<String, String>,
    ): String {
        val template = schema.types.getValue(checkNotNull(node.node("child").text("path")).removePrefix("::"))
        val names = template.nodes("typeParams").map { checkNotNull(it.text("path")).removePrefix("::") }
        return write(template.node("child"), bound + names.zip(node.nodes("typeArgs").map { write(it, bound) }))
    }

    private fun union(
        node: SchemaNode,
        bound: Map<String, String>,
    ): String {
        val members = node.nodes("members").filter { release in it.span }
        // What the game saves. It reads the other members too, but never writes them.
        val saved = members.filter { it.has("canonical") }.ifEmpty { members }
        return if (saved.isEmpty()) NONE else unionOf(saved.map { write(it, bound) })
    }

    private fun fields(
        node: SchemaNode,
        bound: Map<String, String>,
    ): List<String> =
        node.nodes("fields").filter { release in it.span }.flatMap { field ->
            if (field.kind == "spread") spread(field.node("type"), bound) else listOf(field(field, bound))
        }

    private fun spread(
        type: SchemaNode,
        bound: Map<String, String>,
    ): List<String> {
        var target = type
        while (target.kind == "reference") target = schema.types.getValue(checkNotNull(target.text("path")).removePrefix("::"))
        return if (target.kind == "struct") fields(target, bound) else listOf("...${target.text("registry")}")
    }

    private fun field(
        field: SchemaNode,
        bound: Map<String, String>,
    ): String {
        val type = write(field.node("type"), bound)
        val name = field.text("key") ?: return "[${write(field.node("key"), bound)}]:$type"
        return "$name${if (field.isOptional) "?" else ""}:$type"
    }

    private fun string(node: SchemaNode): String {
        if (node.has("text_component")) return "richtext"
        if (!node.has("id")) return "string${node.range(isLength = true)}"
        val registry = node.registry() ?: return "id"
        val start =
            when (registry.tags) {
                null -> "id"
                "allowed" -> "#id"
                "required" -> "tag"
                else -> error("`${registry.name}` has tags that are `${registry.tags}`.")
            }
        return "$start:${registry.name}"
    }

    private fun number(node: SchemaNode): String =
        when {
            !node.has("color") -> node.kind + node.range(isLength = node.kind == "int_array")
            node.kind == "int_array" -> "[rgb]"
            else -> "rgb"
        }
}

internal fun compound(fields: List<String>): String = fields.sorted().joinToString(";", "{", "}")

internal fun enumOf(values: List<String>): String = values.joinToString(",", "enum(", ")")

/** One of [members]. A tag of a registry beside a list of its keys is one group, written as `ids`. */
internal fun unionOf(members: List<String>): String {
    val parts = members.flatMap { if (it.startsWith('(')) it.drop(1).dropLast(1).splitOutside('|') else listOf(it) }.toSortedSet()
    for (tag in parts.filter { it.startsWith("#id:") }) {
        val listed = "[${tag.drop(1)}]"
        if (parts.remove(listed)) {
            parts -= tag
            parts += "ids:${tag.removePrefix("#id:")}"
        }
    }
    return parts.singleOrNull() ?: parts.joinToString("|", "(", ")")
}
