package com.typewritermc.engine.minecraft.text

import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.Color
import com.typewritermc.types.TypewriterType

/**
 * Text with colours, clicks and hovers, as the MiniMessage [text] its creator wrote. The platform adapter turns it into
 * the game's own text. MiniMessage refuses old `§` codes, so a rich text never holds one.
 */
@JvmInline
@TypewriterType(id = RICH_TEXT_TYPE_ID)
value class RichText(
    val text: String,
) {
    init {
        require(LEGACY_CODE !in text) { "Rich text cannot hold a `§` code. Write a tag such as `<red>`." }
    }
}

/** One part of a rich text template, which knows whether its creator wrote it or a formula gave it. */
@TypewriterType(id = RICH_TEXT_PART_TYPE_ID)
sealed interface RichTextPart {
    /** MiniMessage the creator wrote around the holes. */
    @TypewriterType(id = RICH_TEXT_MARKUP_TYPE_ID)
    data class Markup(
        val text: String,
    ) : RichTextPart

    /** Plain text from a hole. It never becomes formatting. */
    @TypewriterType(id = RICH_TEXT_LITERAL_TYPE_ID)
    data class Literal(
        val text: String,
    ) : RichTextPart

    /** Formatted text from a hole. Its formatting ends where it ends. */
    @TypewriterType(id = RICH_TEXT_EMBEDDED_TYPE_ID)
    data class Embedded(
        val text: RichText,
    ) : RichTextPart
}

/** How string templates make a [RichText]. A value enters as plain text unless it is rich text itself. */
@TypewriterFormulaProvider
object RichTextFormulas {
    /** The rich text a string template builds. Fails when a value does not suit the tag its hole stands in. */
    fun template(parts: List<RichTextPart>): RichText = RichText(miniMessageOf(parts))

    fun String.markup(): RichTextPart = RichTextPart.Markup(this)

    fun String.interpolate(): RichTextPart = RichTextPart.Literal(this)

    fun RichText.interpolate(): RichTextPart = RichTextPart.Embedded(this)

    /** A colour enters as `#rrggbb`, or as `#rrggbbaa` when it is see-through. */
    fun Color.interpolate(): RichTextPart {
        val hex = argb.toString(HEX).padStart(ARGB_DIGITS, '0')
        val alpha = hex.take(2)
        return RichTextPart.Literal("#" + hex.drop(2) + if (alpha == "ff") "" else alpha)
    }

    /** Reads this text as MiniMessage. Only for text you trust, since its tags take effect. */
    fun String.format(): RichText = RichText(this)
}

/**
 * The tag a template puts around [RichTextPart.Embedded] text: `<embed:'...'>` is the rich text in its argument, read on
 * its own, so neither an open tag nor a `<reset>` in it reaches the text around it.
 */
const val EMBED_TAG = "embed"

internal const val LEGACY_CODE = '§'
private const val HEX = 16
private const val ARGB_DIGITS = 8

const val RICH_TEXT_TYPE_ID = "1657b41acda445eaa9d2eb5e5557cf41"
const val RICH_TEXT_PART_TYPE_ID = "98a670f86618479d92401a24f5459d24"
const val RICH_TEXT_MARKUP_TYPE_ID = "d9bd3db5e0744e64b06563b524ef1c89"
const val RICH_TEXT_LITERAL_TYPE_ID = "3e147041a459469691d472bd4f4896e8"
const val RICH_TEXT_EMBEDDED_TYPE_ID = "8c14ff3b63eb4e2d8f032e98c40eba3b"
