package com.typewritermc.minecraft.schema

private val KOTLIN_TYPES =
    mapOf(
        "flag" to "Boolean",
        "int" to "Int",
        "ubyte" to "Int",
        "long" to "Long",
        "float" to "Float",
        "double" to "Double",
        "text" to "String",
        "seconds" to "Duration",
        "ticks" to "Duration",
        "endless" to "Duration?",
        "rgb" to "Color",
        "richtext" to "RichText",
        "item" to "Item",
        "tags" to "Nbt.Compound",
        "id" to "NamespacedKey",
        "account" to "AccountId",
        "block" to "BlockLocation",
        "components" to "Set<ItemComponent>",
        "tests" to "Set<ComponentTest>",
    )

internal fun Type.kotlin(): String =
    when (name) {
        "list" -> "List<${arguments.single().kotlin()}>"
        "map" -> "Map<${arguments.joinToString { it.kotlin() }}>"
        "bounds" -> if (isDecimal()) "DecimalRange" else "WholeRange"
        "payload" -> payload()
        else -> KOTLIN_TYPES[name] ?: name
    }

/** Whether these bounds are of a decimal number. */
internal fun Type.isDecimal(): Boolean = arguments.singleOrNull()?.name == "double"

/** The record that holds the saved data of something with a type of its own, or of anything. */
internal fun Type.payload(): String =
    when (val kind = arguments.singleOrNull()?.name) {
        null -> "SavedData"
        "entity_type" -> "SavedEntity"
        "block_entity_type" -> "SavedBlockEntity"
        else -> error("Nothing holds the saved data of a `$kind`.")
    }

internal fun Field.kotlinType(): String = type.kotlin().let { if (isNullable && !it.endsWith('?')) "$it?" else it }

/** The default a data class gives this field. */
internal fun Field.kotlinDefault(): String? = default ?: "null".takeIf { isNullable }

/** The statements that refuse a value of this field the game would. */
internal fun Field.checks(): List<String> = type.checks(if (kotlinType().endsWith('?')) "$name?." else "$name.", name.words())

/** The types whose values one function checks whole. */
private val CHECKED_WHOLE =
    mapOf(
        "rgb" to "requireOpaque()",
        "tags" to "requireKeepable()",
        "components" to "requireOneOfEachKind()",
        "tests" to "requireOneOfEachTest()",
    )

/** The statements that refuse a value of this type the game would. [access] leads to a member of the value. */
private fun Type.checks(
    access: String,
    what: String,
): List<String> =
    when (name) {
        in CHECKED_WHOLE -> listOf(access + CHECKED_WHOLE.getValue(name))
        "list" -> listChecks(access, what)
        "map" -> emptyList<String>().also { requireUnchecked(arguments.last(), what) }
        else -> listOfNotNull(numberCheck(what)?.let { access + it })
    }

private fun requireUnchecked(
    type: Type,
    what: String,
) = check(type.checks("", what).isEmpty()) { "Nothing checks the values of the map $what." }

private fun Type.numberCheck(what: String): String? {
    val limits = range?.arguments(suffix = if (name == "float") "f" else "").orEmpty()
    return when (name) {
        "int" -> "requireWhole(\"$what\"$limits)".takeIf { range != null }
        "ubyte" -> "requireWhole(\"$what\", least = 0, most = 255)"
        "float" -> "requireDecimal(\"$what\"$limits)"
        "double" -> "requireFinite(\"$what\")"
        "text" -> "requireLength(\"$what\"$limits)".takeIf { range != null }
        "seconds" -> "requireSeconds(\"$what\", isAbove = ${range?.above == true})"
        "ticks", "endless" -> "requireTicks(\"$what\"$limits)"
        else -> null
    }
}

private fun Type.listChecks(
    access: String,
    what: String,
): List<String> {
    val inner = arguments.single().checks("it.", what)
    val each = if (inner.isEmpty()) null else "${access}forEach { ${inner.joinToString("; ")} }"
    return listOfNotNull(range?.let { "${access}requireSize(\"$what\"${it.arguments()})" }, each)
}

private fun Range.arguments(suffix: String = ""): String =
    listOfNotNull(
        least?.let { if (above) "above = $it$suffix" else "least = $it$suffix" },
        most?.let { "most = $it$suffix" },
    ).joinToString("") { ", $it" }
