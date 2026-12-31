package com.typewritermc.minecraft.schema

import java.security.MessageDigest

internal const val ITEM_PACKAGE = "com.typewritermc.engine.minecraft.item"
internal const val KEY_PACKAGE = "com.typewritermc.engine.minecraft.key"
internal const val PAPER_PACKAGE = "com.typewritermc.engine.paper.item"

/** Kotlin source, line by line. */
internal class Code {
    private val text = StringBuilder()
    private var depth = 0

    fun line(line: String = "") {
        if (line.isNotEmpty()) text.append("    ".repeat(depth)).append(line)
        text.append('\n')
    }

    fun block(
        open: String,
        close: String = "}",
        inside: Code.() -> Unit,
    ) {
        line(open)
        depth++
        inside()
        depth--
        line(close)
    }

    override fun toString(): String = text.toString()
}

/** A source file with [inside] and the imports of [known] it needs, by the simple name of each. */
internal fun sourceFile(
    packageName: String,
    known: Map<String, String>,
    inside: Code.() -> Unit,
): String {
    val body = Code().apply(inside).toString()
    val words = Regex("\\w+").findAll(body).mapTo(HashSet()) { it.value }
    val imports = known.filter { (name, path) -> name in words && path != "$packageName.$name" }.values.sorted()
    return buildString {
        append("// Written by the build from items.shapes of the minecraft-schema module. Change that file instead.\n\n")
        append("package $packageName\n\n")
        imports.forEach { append("import $it\n") }
        append('\n').append(body)
    }
}

/** Every name a generated file can use from elsewhere. */
internal fun Shapes.importable(): Map<String, String> {
    val items = records().map(Shape::name) + components.map(Component::name) + COMMON_ITEM_NAMES
    return items.associateWith { "$ITEM_PACKAGE.$it" } + keys.keys.associateWith { "$KEY_PACKAGE.$it" } + OTHER_NAMES
}

private val COMMON_ITEM_NAMES =
    listOf("GameVersion", "ItemComponent", "WholeRange", "DecimalRange", "Item", "Nbt", "AccountId")

private val OTHER_NAMES =
    listOf(
        "com.typewritermc.configuration.default",
        "com.typewritermc.discovery.Authoring",
        "com.typewritermc.engine.minecraft.key.NamespacedKey",
        "com.typewritermc.engine.minecraft.space.BlockLocation",
        "com.typewritermc.engine.minecraft.text.RichText",
        "com.typewritermc.types.Color",
        "com.typewritermc.types.TypewriterDisplay",
        "com.typewritermc.types.TypewriterType",
        "kotlin.time.Duration",
        "kotlin.time.Duration.Companion.milliseconds",
        "kotlin.time.Duration.Companion.seconds",
    ).associateBy { it.substringAfterLast('.') }

/** The id of a generated type. It only follows from the Kotlin name, so it stays the same until that changes. */
internal fun typeId(name: String): String {
    val hash =
        MessageDigest
            .getInstance("SHA-256")
            .digest("typewritermc:minecraft $name".toByteArray())
            .joinToString("") { "%02x".format(it) }
    // The digits a version 7 id has at these places.
    return hash.replaceRange(12, 13, "7").replaceRange(16, 17, "8").take(ID_LENGTH)
}

private const val ID_LENGTH = 32

/** `minReach` as the words `min reach`. */
internal fun String.words(): String = replace(Regex("[A-Z]")) { " " + it.value.lowercase() }

internal fun Release.kotlin(): String = if (third == 0) "GameVersion($first, $second)" else "GameVersion($first, $second, $third)"

/** The arguments that limit something to this span, each after a comma. */
internal fun Span.arguments(): String =
    listOfNotNull(since?.let { "since = ${it.kotlin()}" }, before?.let { "before = ${it.kotlin()}" }).joinToString("") { ", $it" }

/** The shapes with each list test written out as the records it consists of. */
internal fun Shapes.records(): List<Shape> =
    shapes.values.flatMap { shape ->
        if (shape !is ListTest) return@flatMap listOf(shape)
        val count = "${shape.name}Count"
        listOf(
            Record(
                name = shape.name,
                note = "${shape.note} $LIST_TEST_NOTE",
                path = null,
                wraps = null,
                fields =
                    listOf(
                        plainField("contains", Type("list", listOf(shape.element)), default = "emptyList()"),
                        plainField("count", Type("list", listOf(Type(count))), default = "emptyList()"),
                        plainField("size", Type("bounds"), default = "WholeRange()"),
                    ),
            ),
            Record(
                name = count,
                note = "How many pass the [test].",
                path = null,
                wraps = null,
                fields = listOf(plainField("test", shape.element), plainField("count", Type("bounds"), default = "WholeRange()")),
            ),
        )
    }

private const val LIST_TEST_NOTE =
    "Each of [contains] has to be there, each of [count] as often as it says, and [size] is how many there are."

private fun plainField(
    name: String,
    type: Type,
    default: String? = null,
) = Field(
    wire = name,
    name = name,
    type = type,
    span = Span(),
    isOptional = false,
    default = default,
    isCompact = false,
    taggedBefore = null,
    deviations = emptyList(),
    note = null,
)

/** The cases of a shape that is one of several, or null for any other. */
internal fun Shape.cases(): List<Case>? =
    when (this) {
        is Either -> cases
        is Variants -> cases
        is Keyed -> cases + rest
        is Choice, is Group, is ListTest, is Record -> null
    }
