package com.typewritermc.engine.minecraft.text

// A template is MiniMessage with holes. MiniMessage has no notion of a hole, so the values are written into the source,
// each one for the place it stands in: a value in the text cannot open a tag, and a value in a tag cannot leave its
// argument. The scanner reads tags as MiniMessage's own TokenParser does, holes counting as one ordinary character.

/** The MiniMessage of [parts]. Text without holes stays exactly as it was written. */
internal fun miniMessageOf(parts: List<RichTextPart>): String {
    val chars = StringBuilder()
    val holes = mutableMapOf<Int, RichTextPart>()
    for (part in parts) {
        if (part is RichTextPart.Markup) {
            chars.append(part.text)
        } else {
            if (part is RichTextPart.Literal) requireNoCodes(part.text)
            holes[chars.length] = part
            chars.append(HOLE)
        }
    }
    return HoledText(chars.toString(), holes).miniMessage()
}

/** The game reads a `§` code even in plain text, so a value with one could never show as the text it is. */
private fun requireNoCodes(value: String) =
    require(LEGACY_CODE !in value) {
        "`$value` holds a `§`, which the game reads as formatting. Take it out of the value before it goes into rich text."
    }

/** Source text in which the characters at the keys of [holes] stand for values. */
internal class HoledText(
    val chars: String,
    val holes: Map<Int, RichTextPart>,
) {
    /** The character written at [index], or null where a value stands or the text has ended. */
    fun written(index: Int): Char? = chars.getOrNull(index)?.takeIf { index !in holes }

    fun slice(
        start: Int,
        end: Int,
    ) = HoledText(chars.substring(start, end), holes.filterKeys { it in start until end }.mapKeys { (at, _) -> at - start })

    /** This text without the characters at [dropped]. */
    private fun without(dropped: Set<Int>): HoledText {
        val kept = chars.indices.filterNot { it in dropped }
        val moved = kept.withIndex().mapNotNull { (at, old) -> holes[old]?.let { at to it } }.toMap()
        return HoledText(kept.map { chars[it] }.joinToString(""), moved)
    }

    /** This text with each hole filled by [value]. */
    inline fun filled(value: (at: Int, part: RichTextPart) -> String): String =
        buildString { chars.forEachIndexed { at, char -> holes[at]?.let { append(value(at, it)) } ?: append(char) } }

    /** What an argument of a tag means, without its quotes. */
    fun unquoted(): HoledText {
        val quote = chars.firstOrNull()?.takeIf { it in QUOTES && 0 !in holes } ?: return this
        val closed = chars.length > 1 && chars.last() in QUOTES && chars.lastIndex !in holes
        val inner = slice(1, if (closed) chars.length - 1 else chars.length)
        return inner.without(inner.escapes { it == quote || it == ESCAPE })
    }

    /** Where a backslash stands that only escapes the character after it. */
    fun escapes(escapable: (Char) -> Boolean): Set<Int> {
        val found = mutableSetOf<Int>()
        var at = 0
        while (at < chars.length) {
            if (chars[at] == ESCAPE && at + 1 !in holes && chars.getOrNull(at + 1)?.let(escapable) == true) found += at++
            at++
        }
        return found
    }

    /** This text as MiniMessage that shows it, with its tags in effect and its values as they are. */
    fun miniMessage(): String {
        if (holes.isEmpty()) return chars
        val tags = TagScanner(this).tags()
        val misreadable = misreadable()
        return buildString {
            var at = 0
            while (at < chars.length) {
                val tag = tags[at]
                if (tag == null) {
                    if (at in misreadable) append(ESCAPE)
                    append(holes[at]?.inText() ?: chars[at].toString())
                    at++
                } else {
                    append(tag.written())
                    at = tag.end + 1
                }
            }
        }
    }

    /**
     * Where a character means itself, but a value after it could give it another meaning: a `<` that opens no tag, which
     * the value could complete to one, and a backslash that could escape the start of the value.
     */
    private fun misreadable(): Set<Int> {
        val escaping = escapes { it == ESCAPE || it == TAG_START }
        return chars.indices.filterTo(mutableSetOf()) { at ->
            val escaped = at in escaping || at - 1 in escaping
            !escaped && (written(at) == TAG_START || (written(at) == ESCAPE && at + 1 in holes))
        }
    }
}

private fun RichTextPart.inText(): String =
    when (this) {
        is RichTextPart.Markup -> {
            text
        }

        is RichTextPart.Literal -> {
            text.replace("\\", "\\\\").replace("<", "\\<")
        }

        is RichTextPart.Embedded -> {
            val source = text.text
            if (source.none { it == TAG_START || it == ESCAPE }) source else "<$EMBED_TAG:${quoted(source)}>"
        }
    }

/** [text] as one argument of a tag. */
private fun quoted(text: String): String {
    val quote = if ('\'' in text && '"' !in text) '"' else '\''
    return quote + text.replace("\\", "\\\\").replace("$quote", "\\$quote") + quote
}

/** One tag of [source], from its `<` at [start] to its `>` at [end]. */
internal class ScannedTag(
    private val source: HoledText,
    private val start: Int,
    val end: Int,
    private val loneQuote: Boolean,
) {
    val closing = source.chars[start + 1] == '/'
    val selfClosing = !closing && source.chars[end - 1] == '/' && end - 1 > start + 1
    private val pieces: List<HoledText> =
        arguments(source.slice(if (closing) start + 2 else start + 1, if (selfClosing) end - 1 else end))
    private val name = pieces.first().unquoted()

    /** Whether MiniMessage would look for a tag of this name. Anything else between `<` and `>` is text. */
    val named: Boolean get() = name.chars.isNotEmpty() && NAME.matches(name.filled { _, _ -> "" })

    /** The name the game looks this tag up by. */
    val lookup: String get() = name.chars.lowercase()

    /** What each argument means, without its quotes. */
    val arguments: List<String> get() = pieces.drop(1).map { it.unquoted().chars }

    fun written(): String {
        val untouched = source.chars.substring(start, end + 1)
        val holed = (start..end).any { it in source.holes }
        // A quote without a partner is an ordinary character only while no value further on brings one.
        if (!holed && !loneQuote) return untouched
        val written = if (name.holes.isEmpty()) name.chars else tagColour(name)
        val meant = pieces.drop(1).map { it.unquoted() }
        val arguments = if (holed) checkedArguments(written.lowercase(), meant) else meant.map { it.chars }
        return buildString {
            append(if (closing) "</" else "<").append(written)
            arguments.forEach { append(':').append(quoted(it)) }
            append(if (selfClosing) "/>" else ">")
        }
    }
}

/** Finds the tags of [source] as MiniMessage does: from left to right, with at most one tag open. */
internal class TagScanner(
    private val source: HoledText,
) {
    private val tags = mutableMapOf<Int, ScannedTag>()
    private var at = 0

    /** Where the open tag starts, or null outside a tag. */
    private var open: Int? = null
    private var loneQuote = false

    /** The tags by where they start, from left to right. */
    fun tags(): Map<Int, ScannedTag> {
        while (at < source.chars.length) {
            read()
            at++
            // A tag the text ends in is no tag.
            val unclosed = open.takeIf { at >= source.chars.length }
            if (unclosed != null) {
                readAsText(unclosed)
                at++
            }
        }
        return tags
    }

    /** Reads what stands at [at] and leaves [at] on its last character. */
    private fun read() {
        val char = source.written(at)
        val start = open
        when {
            escapesNext() -> {
                open = null
                at++
            }

            char == TAG_START -> {
                open = at
                loneQuote = false
            }

            start == null -> {
                Unit
            }

            char == TAG_END -> {
                close(start)
            }

            char != null && char in QUOTES -> {
                readString(char, start)
            }
        }
    }

    /** Outside a tag a backslash also escapes itself; inside one it only makes the next `<` text. */
    private fun escapesNext(): Boolean {
        if (source.written(at) != ESCAPE) return false
        val next = source.written(at + 1)
        return next == TAG_START || (next == ESCAPE && open == null)
    }

    private fun close(start: Int) {
        if (at > start + 1) {
            val tag = ScannedTag(source, start, at, loneQuote)
            if (tag.named) tags[start] = tag
        }
        open = null
    }

    private fun readString(
        quote: Char,
        start: Int,
    ) {
        val close = source.closingQuote(at)
        when {
            close != null -> {
                at = close
            }

            source.nextOf(quote, at + 1) == null -> {
                loneQuote = true
            }

            // The string never ends, so the `<` is text.
            else -> {
                readAsText(start)
            }
        }
    }

    /** The `<` at [start] opens no tag, so reading goes on after it. */
    private fun readAsText(start: Int) {
        at = start
        open = null
    }
}

private fun HoledText.nextOf(
    char: Char,
    from: Int,
): Int? = (from until chars.length).firstOrNull { written(it) == char }

/** Where the string that opens at [open] closes, or null when it never does. */
private fun HoledText.closingQuote(open: Int): Int? {
    val quote = chars[open]
    var at = open + 1
    while (at < chars.length) {
        val char = written(at)
        if (char == quote) return at
        val next = written(at + 1)
        if (char == ESCAPE && (next == quote || next == ESCAPE)) at++
        at++
    }
    return null
}

/** The name and arguments of the tag that holds [content], split at each `:` outside quotes that starts no `://`. */
private fun arguments(content: HoledText): List<HoledText> {
    val chars = content.chars
    val pieces = mutableListOf<HoledText>()
    var start = 0
    var at = 0
    while (at < chars.length) {
        val char = content.written(at)
        when {
            char == ':' && !chars.startsWith("://", at) -> {
                pieces += content.slice(start, at)
                start = at + 1
            }

            char != null && char in QUOTES -> {
                at = content.closingQuote(at) ?: chars.length
            }
        }
        at++
    }
    return pieces + content.slice(start, chars.length)
}

private val NAME = Regex("[!?#]?[A-Za-z0-9_-]*")
internal val QUOTES = setOf('\'', '"')
private const val HOLE = '￼'
internal const val TAG_START = '<'
private const val TAG_END = '>'
internal const val ESCAPE = '\\'
