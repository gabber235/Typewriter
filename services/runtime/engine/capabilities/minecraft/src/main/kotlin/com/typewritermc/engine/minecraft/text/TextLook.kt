package com.typewritermc.engine.minecraft.text

/**
 * What this text looks like, equal for two texts only when the game shows them the same. A preview leaves some of a text
 * out, such as its clicks, its fonts and whether italic is off or was never set, so a text that could have any of that is
 * equal only to one written the same.
 */
internal fun RichText.look(): Any = if (isAllPreviewed(text)) styled() else this

private fun isAllPreviewed(source: String): Boolean =
    TagScanner(HoledText(source, emptyMap())).tags().values.filterNot(ScannedTag::closing).all { tag ->
        when (tag.lookup) {
            EMBED_TAG -> tag.arguments.take(1).all(::isAllPreviewed)

            in PREVIEWED -> true

            // An argument can turn a decoration off.
            in SWITCHED_ON -> tag.arguments.isEmpty()

            else -> colourOf(tag.lookup) != null
        }
    }

private val PREVIEWED = setOf("color", "colour", "c", "gradient", "transition", "rainbow", "br", "newline", RESET)
private val SWITCHED_ON =
    setOf("bold", "b", "italic", "em", "i", "underlined", "u", "strikethrough", "st", "obfuscated", "obf")
