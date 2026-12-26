package com.typewritermc.engine.minecraft.text

import java.net.URI
import java.net.URLEncoder

// What each argument of a tag takes. Quoting keeps a value inside its argument, but the argument itself can still be
// read further: a hover holds MiniMessage, and a click can hold a command or an address. Each kind below puts a value
// in so that it stays one value there too, and refuses one that cannot.

/** Writes one argument, with its values checked against what the argument takes. */
internal typealias ArgumentWriter = (HoledText) -> String

/** The arguments of tag [name], with their values checked against what the tag takes. */
internal fun checkedArguments(
    name: String,
    arguments: List<HoledText>,
): List<String> {
    val written = mutableListOf<String>()
    for ((index, argument) in arguments.withIndex()) {
        // Only an argument with a hole is checked: what the creator wrote stays as it is.
        val write = if (argument.holes.isEmpty()) HoledText::chars else argumentOf(name, index, written, arguments.size)
        written += write(argument)
    }
    return written
}

/** The colour that a hole gives as the name of a tag, as in `<${colour}>`. */
internal fun tagColour(name: HoledText): String {
    val colour = name.plain("the name of a tag")
    require(COLOUR.matches(colour)) {
        "`$colour` is not a colour, and only a colour can name a tag. Write `\\<` to show a `<`."
    }
    return colour
}

/** How argument [index] of tag [name] is written, after [before] and among [count] arguments. */
private fun argumentOf(
    name: String,
    index: Int,
    before: List<String>,
    count: Int,
): ArgumentWriter =
    when (name) {
        "gradient", "transition" -> gradientArgument(index, count)
        "font" -> if (count == 1) KEY_ARGUMENT else KEY_PART_ARGUMENT.takeIf { index < 2 }
        "hover" -> hoverArgument(index, before)
        "click" -> clickArgument(index, before)
        in TRANSLATION_TAGS -> TRANSLATION_TAGS.getValue(name).getOrNull(index) ?: HoledText::miniMessage
        else -> TAG_ARGUMENTS[name]?.getOrNull(index)
    } ?: throw IllegalArgumentException(
        "A value cannot stand in part ${index + 1} of `<$name>`. Use one tag for each case, or write `\\<` to show a `<`.",
    )

/** Colours, of which the last can be a phase instead. */
private fun gradientArgument(
    index: Int,
    count: Int,
): ArgumentWriter = if (index > 0 && index == count - 1) COLOUR_OR_PHASE_ARGUMENT else COLOUR_ARGUMENT

private fun hoverArgument(
    index: Int,
    before: List<String>,
): ArgumentWriter? =
    when (index) {
        0 -> {
            checked("a hover action", Regex("show_text|show_item|show_entity"))
        }

        else -> {
            when (before.first()) {
                "show_text" -> HoledText::miniMessage.takeIf { index == 1 }
                "show_item" -> listOf(KEY_ARGUMENT, COUNT_ARGUMENT).getOrNull(index - 1)
                "show_entity" -> listOf(KEY_ARGUMENT, UUID_ARGUMENT, HoledText::miniMessage).getOrNull(index - 1)
                else -> null
            }
        }
    }

private fun clickArgument(
    index: Int,
    before: List<String>,
): ArgumentWriter? =
    when (index) {
        0 -> {
            checked("a click action", Regex("open_url|run_command|suggest_command|copy_to_clipboard|change_page"))
        }

        1 -> {
            when (before.first()) {
                "open_url" -> HoledText::address
                "run_command", "suggest_command" -> HoledText::command
                "copy_to_clipboard" -> PLAIN_ARGUMENT
                "change_page" -> COUNT_ARGUMENT
                else -> null
            }
        }

        else -> {
            null
        }
    }

/** This text with its values as they are. Formatted text has no plain form, so it cannot stand in [place]. */
private fun HoledText.plain(place: String): String = filled { _, part -> part.plain(place) }

private fun RichTextPart.plain(place: String): String {
    require(this is RichTextPart.Literal) { "Formatted text cannot be $place. Use plain text there." }
    return text
}

private fun checked(
    what: String,
    pattern: Regex,
): ArgumentWriter =
    { argument ->
        argument.plain(what).also { require(pattern.matches(it)) { "`$it` is not $what." } }
    }

/**
 * A command in which each value stays one argument. Outside quotes a value is one word that the game reads as plain, so
 * no space, selector or range gets in. Inside quotes it can be any text on one line, and its own quotes are escaped as
 * the game's commands read them.
 */
private fun HoledText.command(): String {
    val quotes = commandQuotes()
    return filled { at, part ->
        val value = part.plain("part of a command")
        require(chars.take(at).trimStart().any(Char::isWhitespace)) {
            "A value cannot choose which command runs. Write the command and use values for its arguments."
        }
        val quote = quotes[at]
        if (quote == null) {
            require(COMMAND_WORD.matches(value)) {
                "`$value` is not one word a command can take. Put quotes around the value if the command reads quoted text."
            }
            value
        } else {
            require(value.none(Char::isISOControl)) { "A value in a command must stay on one line." }
            value.replace("\\", "\\\\").replace("$quote", "\\$quote")
        }
    }
}

/** The quote each hole of a command stands inside, as the game reads quotes: they open only at the start of an argument. */
private fun HoledText.commandQuotes(): Map<Int, Char> {
    val quotes = mutableMapOf<Int, Char>()
    var open: Char? = null
    var at = 0
    while (at < chars.length) {
        val char = chars[at]
        when {
            at in holes -> open?.let { quotes[at] = it }
            open != null && char == '\\' -> at = escapedInCommand(at)
            char == open -> open = null
            open == null && opensQuote(at) -> open = char
        }
        at++
    }
    return quotes
}

private fun HoledText.opensQuote(at: Int): Boolean = chars[at] in QUOTES && chars.getOrNull(at - 1)?.isWhitespace() == true

/** Where the character stands that the backslash at [at] escapes. */
private fun HoledText.escapedInCommand(at: Int): Int {
    require(at + 1 !in holes) { "A backslash cannot stand right before a value in a command." }
    return at + 1
}

/**
 * A web address. A value that starts it is the whole start of an address. Within the name of the site it is one label,
 * and after it any text, encoded so it stays one piece of the path or query.
 */
private fun HoledText.address(): String {
    val site = SITE.find(chars)?.range?.takeIf { range -> range.none { it in holes } }
    val siteEnd = site?.let { chars.indexOfAny(charArrayOf('/', '?', '#'), it.last + 1).takeIf { end -> end >= 0 } ?: chars.length }
    val address =
        filled { at, part ->
            val value = part.plain("a web address")
            when {
                siteEnd == null -> {
                    require(at == 0) { "A web address starts with `https://` or `http://`." }
                    value
                }

                at < siteEnd -> {
                    require(SITE_LABEL.matches(value)) { "`$value` cannot be part of the name of a site." }
                    value
                }

                else -> {
                    URLEncoder.encode(value, Charsets.UTF_8).replace("+", "%20")
                }
            }
        }
    val uri = runCatching { URI(address) }.getOrNull()
    require(uri != null && uri.scheme?.lowercase() in setOf("http", "https") && !uri.host.isNullOrEmpty()) {
        "`$address` is not a web address. Write one that starts with `https://`."
    }
    return address
}

private const val NAMED_COLOUR =
    "black|dark_blue|dark_green|dark_aqua|dark_red|dark_purple|gold|gray|grey|dark_gray|dark_grey|blue|green|aqua|red|" +
        "light_purple|yellow|white"
private const val HEX_DIGIT = "[0-9A-Fa-f]"
private val COLOUR = Regex("$NAMED_COLOUR|#$HEX_DIGIT{6}")
private val COMMAND_WORD = Regex("[A-Za-z0-9_.:/+-]+")
private val SITE = Regex("^https?://", RegexOption.IGNORE_CASE)
private val SITE_LABEL = Regex("[A-Za-z0-9-]+")

private val PLAIN_ARGUMENT = { argument: HoledText -> argument.plain("the text of a tag that takes no formatting") }
private val COLOUR_ARGUMENT = checked("a colour, such as `red` or `#ff8800`", COLOUR)
private val SHADOW_ARGUMENT =
    checked("a colour, such as `red`, `#ff8800` or `#ff880080`", Regex("$NAMED_COLOUR|#$HEX_DIGIT{6}($HEX_DIGIT{2})?"))
private val COLOUR_OR_PHASE_ARGUMENT =
    checked("a colour or a number from -1 to 1", Regex("${COLOUR.pattern}|-?(0|1|1\\.0+|0?\\.[0-9]+)"))
private val NUMBER_ARGUMENT = checked("a number from 0 to 1", Regex("0|1|1\\.0+|0?\\.[0-9]+"))
private val RAINBOW_ARGUMENT = checked("a rainbow phase, a whole number with an optional `!` before it", Regex("!?[0-9]{0,9}"))
private val COUNT_ARGUMENT = checked("a whole number from 1", Regex("[1-9][0-9]{0,8}"))
private val KEY_ARGUMENT = checked("a key, such as `minecraft:stone`", Regex("([a-z0-9_.-]+:)?[a-z0-9_./-]+"))
private val KEY_PART_ARGUMENT = checked("part of a key", Regex("[a-z0-9_./-]+"))
private val TRANSLATION_KEY_ARGUMENT = checked("a translation or key bind name", Regex("[A-Za-z0-9_.:/-]+"))
private val HEAD_ARGUMENT = checked("a player name, a UUID or a texture key", Regex("[A-Za-z0-9_.:/-]+"))
private val WORD_ARGUMENT = checked("one name on the scoreboard", Regex("[A-Za-z0-9_.+-]+"))
private val UUID_ARGUMENT = checked("a UUID", Regex("$HEX_DIGIT{8}(-$HEX_DIGIT{4}){3}-$HEX_DIGIT{12}"))

/** The arguments of each tag that takes a fixed number of them. */
private val TAG_ARGUMENTS: Map<String, List<ArgumentWriter>> =
    mapOf(
        "color" to listOf(COLOUR_ARGUMENT),
        "colour" to listOf(COLOUR_ARGUMENT),
        "c" to listOf(COLOUR_ARGUMENT),
        "shadow" to listOf(SHADOW_ARGUMENT, NUMBER_ARGUMENT),
        "rainbow" to listOf(RAINBOW_ARGUMENT),
        "key" to listOf(TRANSLATION_KEY_ARGUMENT),
        "insert" to listOf(PLAIN_ARGUMENT),
        "insertion" to listOf(PLAIN_ARGUMENT),
        "sprite" to listOf(KEY_ARGUMENT, KEY_ARGUMENT),
        "head" to listOf(HEAD_ARGUMENT),
        "score" to listOf(WORD_ARGUMENT, WORD_ARGUMENT),
        EMBED_TAG to listOf(HoledText::miniMessage),
    )

/** The first arguments of each tag that shows a translation. Every argument after them is rich text. */
internal val TRANSLATION_TAGS: Map<String, List<ArgumentWriter>> =
    listOf("lang", "tr", "translate").associateWith { listOf(TRANSLATION_KEY_ARGUMENT) } +
        listOf("lang_or", "tr_or", "translate_or").associateWith { listOf(TRANSLATION_KEY_ARGUMENT, PLAIN_ARGUMENT) }
