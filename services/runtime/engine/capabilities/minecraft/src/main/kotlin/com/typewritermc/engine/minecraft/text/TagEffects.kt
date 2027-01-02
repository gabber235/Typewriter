package com.typewritermc.engine.minecraft.text

import skirout.editor.v1.presentation.MarkupLook

/** The style of a piece of text as a preview shows it. */
internal data class TextStyle(
    val brush: Brush? = null,
    val bold: Boolean = false,
    val italic: Boolean = false,
    val underlined: Boolean = false,
    val strikethrough: Boolean = false,
    val obfuscated: Boolean = false,
)

/**
 * What tag [name] does, or null when the game shows it as text: it has no such tag, or cannot read [arguments]. A text it
 * embeds is read without the tags in [unknown].
 */
internal fun effectOf(
    name: String,
    arguments: List<String>,
    unknown: Set<String>,
): TagEffect? =
    when (name) {
        RESET -> TagEffect.Reset
        "br", "newline" -> TagEffect.Insert(listOf(TextNode.Text("\n")), closed = true)
        EMBED_TAG -> embedded(arguments, unknown)
        "gradient" -> gradient(arguments)
        "transition" -> transition(arguments)
        "rainbow" -> rainbow(arguments)
        in PLACEHOLDERS -> PLACEHOLDERS.getValue(name).effect(arguments)
        in UNSEEN -> unseenTag(name, arguments)
        else -> colourTag(name, arguments) ?: decorationTag(name, arguments)
    }

private fun embedded(
    arguments: List<String>,
    unknown: Set<String>,
): TagEffect? = arguments.firstOrNull()?.let { TagEffect.Insert(readMiniMessage(it, unknown), closed = true) }

private fun colourTag(
    name: String,
    arguments: List<String>,
): TagEffect? {
    val colour = if (name in COLOUR_TAGS) arguments.firstOrNull()?.lowercase() else name
    return colour?.let(::colourOf)?.let(::solid)
}

private fun solid(colour: Int) = TagEffect.Style { it.copy(brush = Solid(colour)) }

private fun decorationTag(
    name: String,
    arguments: List<String>,
): TagEffect? {
    val change = DECORATIONS[name.removePrefix("!")] ?: return null
    val on = !name.startsWith("!") && arguments.firstOrNull() !in OFF
    return TagEffect.Style { change(it, on) }
}

/** The colour [text] writes, by its name or as hexadecimal digits after a `#`. */
internal fun colourOf(text: String): Int? =
    NAMED_COLOURS[text]
        ?: text
            .takeIf { it.startsWith("#") }
            ?.drop(1)
            ?.toIntOrNull(HEX_RADIX)
            ?.let { it and RGB }

/** A tag that changes nothing in a preview. One with an action the game does not have is text. */
private fun unseenTag(
    name: String,
    arguments: List<String>,
): TagEffect? {
    if (arguments.size < UNSEEN.getValue(name)) return null
    val actions = ACTIONS[name]
    return if (actions == null || arguments.first() in actions) TagEffect.Style { it } else null
}

/** A tag that only the game can fill in. It needs [arguments], of which the one at [named] tells a creator most. */
private class PlaceholderTag(
    val arguments: Int,
    val named: Int,
    val closed: Boolean = false,
) {
    fun effect(given: List<String>): TagEffect? =
        if (given.size < arguments) null else TagEffect.Insert(listOf(TextNode.Placeholder(given[named])), closed)
}

private val PLACEHOLDERS: Map<String, PlaceholderTag> =
    TRANSLATION_TAGS.mapValues { (_, writers) -> PlaceholderTag(writers.size, writers.lastIndex) } +
        listOf("sel", "selector", "key").associateWith { PlaceholderTag(1, 0) } +
        listOf("nbt", "data").associateWith { PlaceholderTag(arguments = 3, named = 2) } +
        NEWER_TAGS.associateWith { PlaceholderTag(1, 0, closed = true) } +
        ("score" to PlaceholderTag(2, 1))

/** The tags a preview has nothing to show for, with how many arguments each needs. */
private val UNSEEN: Map<String, Int> =
    mapOf("click" to 2, "hover" to 2, "insert" to 1, "insertion" to 1, "font" to 1, "shadow" to 1, "!shadow" to 0, "pride" to 0)

private val COLOUR_TAGS = setOf("color", "colour", "c")
private val OFF = setOf("false", "off")

private val ACTIONS: Map<String, Set<String>> =
    mapOf(
        "click" to setOf("open_url", "run_command", "suggest_command", "copy_to_clipboard", "change_page"),
        "hover" to setOf("show_text", "show_item", "show_entity"),
    )

private val DECORATIONS: Map<String, (TextStyle, Boolean) -> TextStyle> =
    listOf<Pair<List<String>, (TextStyle, Boolean) -> TextStyle>>(
        listOf("bold", "b") to { style, on -> style.copy(bold = on) },
        listOf("italic", "em", "i") to { style, on -> style.copy(italic = on) },
        listOf("underlined", "u") to { style, on -> style.copy(underlined = on) },
        listOf("strikethrough", "st") to { style, on -> style.copy(strikethrough = on) },
        listOf("obfuscated", "obf") to { style, on -> style.copy(obfuscated = on) },
    ).flatMap { (names, change) -> names.map { it to change } }.toMap()

private val NAMED_COLOURS: Map<String, Int> =
    mapOf(
        "black" to 0x000000,
        "dark_blue" to 0x0000AA,
        "dark_green" to 0x00AA00,
        "dark_aqua" to 0x00AAAA,
        "dark_red" to 0xAA0000,
        "dark_purple" to 0xAA00AA,
        "gold" to 0xFFAA00,
        "gray" to 0xAAAAAA,
        "grey" to 0xAAAAAA,
        "dark_gray" to 0x555555,
        "dark_grey" to 0x555555,
        "blue" to 0x5555FF,
        "green" to 0x55FF55,
        "aqua" to 0x55FFFF,
        "red" to 0xFF5555,
        "light_purple" to 0xFF55FF,
        "yellow" to 0xFFFF55,
        "white" to WHITE,
    )

/** What a field shows of each tag while a creator writes it, where the preview shows all they do. */
internal val WRITTEN_LOOKS: Map<String, MarkupLook> =
    (PLACEHOLDERS.keys + UNSEEN.keys + DECORATIONS.keys.map { "!$it" } + listOf("br", "newline", "transition", "rainbow"))
        .associateWith { MarkupLook.UNSEEN } +
        NAMED_COLOURS.mapValues { (_, colour) -> MarkupLook.ColorWrapper((OPAQUE or colour.toUInt()).toLong()) } +
        (COLOUR_TAGS + "gradient").associateWith { MarkupLook.GIVEN_COLORS } +
        DECORATIONS.mapValues { (_, change) -> lookOf(change(TextStyle(), true)) } +
        (RESET to MarkupLook.PLAIN)

private fun lookOf(style: TextStyle): MarkupLook =
    when {
        style.bold -> MarkupLook.BOLD
        style.italic -> MarkupLook.ITALIC
        style.underlined -> MarkupLook.UNDERLINED
        style.strikethrough -> MarkupLook.STRIKETHROUGH
        else -> MarkupLook.UNSEEN
    }

internal const val OPAQUE = 0xFF000000u
private const val HEX_RADIX = 16
