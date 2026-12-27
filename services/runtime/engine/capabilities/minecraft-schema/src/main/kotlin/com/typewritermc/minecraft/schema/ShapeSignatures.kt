package com.typewritermc.minecraft.schema

private const val SHOWN_BEFORE = "show_in_tooltip?:boolean"

/** The release that moved the switch for a component's own lines to a component of its own. */
private val TOOLTIP_DISPLAY = Release(1, 21, 5)

private val PLAIN_TYPES =
    mapOf(
        "flag" to "boolean",
        "text" to "string",
        "ubyte" to "byte",
        "endless" to "(-1|int@1..)",
        "account" to "int_array@4..4",
        "block" to "{dimension:id:dimension;pos:int_array@3..3}",
        "seconds" to "float",
        "ticks" to "int",
    )

/** Writes described shapes in the form of [SchemaSignatures], and remembers which deviations were of any use. */
internal class ShapeSignatures(
    private val shapes: Shapes,
    private val release: Release,
    private val useful: MutableSet<Deviation>,
) {
    fun of(component: Component): String {
        val own = if (release in component.span) saved(component) else NONE
        return deviating(own, component.deviations)
    }

    private fun saved(component: Component): String {
        val switch = component.oldSwitch?.takeIf { release < TOOLTIP_DISPLAY } ?: return body(component.fields)
        val field = switch.field ?: return compound(written(component.fields) + SHOWN_BEFORE)
        return compound(listOf("$field:${body(component.fields)}", SHOWN_BEFORE))
    }

    fun of(case: Case): String =
        when {
            release !in case.span -> NONE
            case.bare != null && release < case.bare.before -> type(case.fields.first { it.name == case.bare.field }.type)
            else -> body(case.fields)
        }

    fun of(choice: Choice): String = enumOf(choice.values.filter { release in it.span }.map(ChoiceValue::wire))

    fun body(fields: List<Field>): String = fields.whole?.let { deviating(type(it), it.deviations) } ?: compound(written(fields))

    private fun written(fields: List<Field>): List<String> = fields.mapNotNull { written(it) }

    private fun written(field: Field): String? {
        val own = if (release in field.span) type(field) else null
        val says = deviating(own ?: NONE, field.deviations).takeUnless { it == NONE } ?: return null
        val isOptional =
            when (says.first()) {
                '?' -> true
                '!' -> false
                else -> field.isOptional || field.default != null
            }
        return "${field.wire}${if (isOptional) "?" else ""}:${says.trimStart('?', '!')}"
    }

    private fun deviating(
        own: String,
        deviations: List<Deviation>,
    ): String {
        val deviation = deviations.firstOrNull { release in it.span } ?: return own
        if (deviation.signature != own) useful += deviation
        return deviation.signature
    }

    private fun type(field: Field): String {
        val written = type(field.type)
        return when {
            field.isCompact && release >= TOOLTIP_DISPLAY -> unionOf(listOf(written, type(field.type.arguments.single())))
            field.taggedBefore != null && release < field.taggedBefore -> written.replaceFirst("ids:", "tag:")
            else -> written
        }
    }

    private fun type(type: Type): String {
        val range = type.range?.toString().orEmpty()
        return when (type.name) {
            "list" -> "[${type(type.arguments.single())}]$range"
            "map" -> "{[${type(type.arguments[0])}]:${type(type.arguments[1])}}"
            "id", "payload" -> (listOf(type.name) + type.arguments.map(Type::name)).joinToString(":")
            "bounds" -> bounds(type.arguments.singleOrNull()?.name ?: "int")
            else -> shapes.keys[type.name]?.let { "id:${it.registry}" } ?: shapes.shapes[type.name]?.let(::named) ?: plain(type, range)
        }
    }

    private fun plain(
        type: Type,
        range: String,
    ): String = PLAIN_TYPES[type.name].let { if (it == null || range.isNotEmpty()) (it ?: type.name) + range else it }

    private fun named(shape: Shape): String =
        when (shape) {
            is Group -> "ids:${shapes.keys.getValue(shape.key).registry}"
            is ListTest -> listTest(type(shape.element))
            is Either -> unionOf(shape.cases.filter { release in it.span }.map { of(it) })
            is Record -> shape.wraps?.let { unionOf(listOf(type(it), body(shape.fields))) } ?: shape.name
            is Choice, is Variants, is Keyed -> shape.name
        }

    private fun listTest(element: String): String {
        val counted = "[{count:${bounds("int")};test:$element}]"
        return "{contains?:[$element];count?:$counted;size?:${bounds("int")}}"
    }

    private fun bounds(number: String): String = "($number|{max?:$number;min?:$number})"
}
