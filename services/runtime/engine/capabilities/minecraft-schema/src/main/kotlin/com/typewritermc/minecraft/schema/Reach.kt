package com.typewritermc.minecraft.schema

/**
 * Finds what a value holds deep inside: the parts only some releases can keep, and other items. Everything written here
 * is Kotlin that gathers them.
 */
internal class Reach(
    shapes: Shapes,
) {
    private val shapes = shapes.records().associateBy { it.name }

    /** Whether a release could refuse a part of this shape. */
    fun hasLimits(name: String): Boolean = reaches(name, mutableSetOf()) { it.isLimit() }

    /** Whether an item can be inside this shape. */
    fun holdsItems(name: String): Boolean = reaches(name, mutableSetOf()) { it.type.name in HOLDING }

    private fun reaches(
        name: String,
        seen: MutableSet<String>,
        found: (Field) -> Boolean,
    ): Boolean {
        val shape = shapes[name] ?: return false
        if (!seen.add(name)) return false
        if (shape is Choice) return shape.values.any { !it.span.isAlways } && found(LIMITED)
        val cases = shape.cases().orEmpty()
        if (cases.any { !it.span.isAlways || it.bare != null } && found(LIMITED)) return true
        val fields = (shape as? Record)?.fields ?: cases.flatMap(Case::fields)
        return fields.any { field -> field.anyType { type -> found(field.copy(type = type)) || reaches(type.name, seen, found) } }
    }

    private fun Field.anyType(matches: (Type) -> Boolean): Boolean = type.withArguments().any(matches)

    private fun Type.withArguments(): List<Type> = arguments.flatMap { it.withArguments() } + this

    private fun Field.isLimit(): Boolean = !span.isAlways || taggedBefore != null || type.name in LIMITING

    /** Expressions that each give the reasons a release cannot keep [fields]. */
    fun limits(fields: List<Field>): List<String> = fields.flatMap { it.limits() }

    private fun Field.limits(): List<String> =
        buildList {
            val what = "\"${name.words()}\""
            if (!span.isAlways) add("only($what, ${isSet()}, version${span.arguments()})")
            if (isNeededInSpan) add("needed($what, $name != null, version${span.arguments()})")
            if (taggedBefore != null) add("tagOnly($what, $name is ${type.name}.Listed, version, ${taggedBefore.kotlin()})")
            type.limits(name, isNullable)?.let(::add)
        }

    /** Kotlin cannot tell what an empty collection holds when it is only compared to. */
    private fun Field.isSet(): String = if (default in EMPTY) "$name.isNotEmpty()" else "$name != ${default ?: "null"}"

    private fun Type.limits(
        value: String,
        isNullable: Boolean,
    ): String? {
        val present = if (isNullable) "$value.orEmpty()" else value
        return when (name) {
            "list" -> arguments.single().limits("it", false)?.let { "$present.flatMap { $it }" }
            "map" -> arguments.last().limits("it", false)?.let { "$present.values.flatMap { $it }" }
            "tests" -> "$present.flatMap { it.limits(version) }"
            "components" -> "$present.componentLimits(version)"
            else -> ownLimits(value, isNullable)
        }
    }

    private fun Type.ownLimits(
        value: String,
        isNullable: Boolean,
    ): String? =
        when {
            name !in LIMITING && !hasLimits(name) -> null
            isNullable -> "$value?.limits(version).orEmpty()"
            else -> "$value.limits(version)"
        }

    /** Arguments for `copy` that each apply `change` to the items in one of [fields]. */
    fun mapHeld(fields: List<Field>): List<String> =
        fields.mapNotNull { field ->
            val place = if (field.wire == null && field.type.name == "list") "" else field.name
            field.type.mapHeld(field.name, field.isNullable, place)?.let { "${field.name} = $it" }
        }

    private fun Type.mapHeld(
        value: String,
        isNullable: Boolean,
        place: String,
    ): String? {
        if (name == "list") return mapListHeld(value, isNullable, place)
        val changed = changed(if (isNullable) "it" else value, place)
        return if (changed != null && isNullable) "$value?.let { $changed }" else changed
    }

    private fun Type.changed(
        value: String,
        place: String,
    ): String? {
        check(name != "map" || !holdsItems(arguments.last().name)) { "Nothing finds the items in the map $value." }
        return when {
            name == "item" -> "change(\"$place\", $value)"
            name == "components" -> "$value.mapHeldAt(\"$place\", change)"
            name == "tests" -> "$value.mapTestsHeldAt(\"$place\", change)"
            holdsItems(name) -> "$value.mapHeld(inside(\"$place\", change))"
            else -> null
        }
    }

    private fun Type.mapListHeld(
        value: String,
        isNullable: Boolean,
        place: String,
    ): String? {
        val inside = listOf(place, "\$index").filter { it.isNotEmpty() }.joinToString(".")
        val changed = arguments.single().mapHeld("each", false, inside) ?: return null
        return "$value${if (isNullable) "?" else ""}.mapIndexed { index, each -> $changed }"
    }

    private companion object {
        val LIMITING = setOf("tags", "payload", "components", "tests")
        val HOLDING = setOf("item", "components", "tests")
        val EMPTY = setOf("emptyList()", "emptySet()", "emptyMap()")

        /** Stands for a value or a case that only some releases have. */
        val LIMITED =
            Field(
                wire = null,
                name = "",
                type = Type(""),
                span = Span(since = Release(1, 0, 0)),
                isOptional = false,
                default = null,
                isCompact = false,
                taggedBefore = null,
                deviations = emptyList(),
                note = null,
            )
    }
}
