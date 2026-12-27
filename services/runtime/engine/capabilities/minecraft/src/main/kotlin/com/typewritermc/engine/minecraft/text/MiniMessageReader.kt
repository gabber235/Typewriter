package com.typewritermc.engine.minecraft.text

// Reads MiniMessage as the game's Adventure does, for places without a game: the panel's preview, and the check of which
// tags a text uses. The Paper tests compare the outcome with Adventure's own.

/** A part of a text that was read. */
internal sealed interface TextNode {
    data class Text(
        val content: String,
    ) : TextNode

    /** What only the game can show, such as a translation, by its [name]. */
    data class Placeholder(
        val name: String,
    ) : TextNode

    data class Group(
        val effect: TagEffect,
        val children: List<TextNode>,
    ) : TextNode
}

/** What a tag does to the text inside it. */
internal sealed interface TagEffect {
    data class Style(
        val change: (TextStyle) -> TextStyle,
    ) : TagEffect

    /** Colours the text inside, of the given length, one character after another. */
    data class Paint(
        val brush: (length: Int) -> Brush,
    ) : TagEffect

    /** Puts [nodes] in its place. Unless it is [closed], the text up to its closing tag follows them. */
    data class Insert(
        val nodes: List<TextNode>,
        val closed: Boolean,
    ) : TagEffect

    data object Reset : TagEffect
}

/** Reads [source] as a server does that does not know the tags in [unknown]. */
internal fun readMiniMessage(
    source: String,
    unknown: Set<String> = emptySet(),
): List<TextNode> = MiniMessageReader(source, unknown).read()

private class MiniMessageReader(
    private val source: String,
    private val unknown: Set<String>,
) {
    private class OpenTag(
        val parts: List<String>,
        val effect: TagEffect,
        val children: MutableList<TextNode>,
    )

    private val root = mutableListOf<TextNode>()
    private val open = mutableListOf<OpenTag>()

    fun read(): List<TextNode> {
        var at = 0
        for ((start, tag) in TagScanner(HoledText(source, emptyMap())).tags()) {
            text(source.substring(at, start))
            if (!read(tag)) text(source.substring(start, tag.end + 1))
            at = tag.end + 1
        }
        text(source.substring(at))
        while (open.isNotEmpty()) closeLast()
        return root
    }

    private fun add(node: TextNode) {
        (open.lastOrNull()?.children ?: root) += node
    }

    private fun text(written: String) {
        if (written.isNotEmpty()) add(TextNode.Text(written.unescaped()))
    }

    /** Whether [tag] does anything. One that does not is text. */
    private fun read(tag: ScannedTag): Boolean {
        if (tag.closing) return close(tag)
        val parts = listOf(tag.lookup) + tag.arguments
        val effect = (if (tag.lookup in unknown) null else effectOf(tag.lookup, tag.arguments, unknown)) ?: return false
        when {
            effect is TagEffect.Reset -> {
                while (open.isNotEmpty()) closeLast()
            }

            effect is TagEffect.Insert && effect.closed -> {
                effect.nodes.forEach(::add)
            }

            else -> {
                val inserted = (effect as? TagEffect.Insert)?.nodes.orEmpty()
                open += OpenTag(parts, effect, inserted.toMutableList())
                if (tag.selfClosing) closeLast()
            }
        }
        return true
    }

    /** Closes the last open tag this one names, with every tag still open inside it. */
    private fun close(tag: ScannedTag): Boolean {
        if (tag.lookup == RESET) return true
        val parts = listOf(tag.lookup) + tag.arguments
        val from = open.indexOfLast { it.parts.take(parts.size) == parts }
        if (from < 0) return false
        while (open.size > from) closeLast()
        return true
    }

    private fun closeLast() {
        val closed = open.removeLast()
        add(TextNode.Group(closed.effect, closed.children))
    }
}

/** The names of the tags in [source], with those in a text that a hover, a translation or an embedded text holds. */
internal fun tagsIn(source: String): Set<String> =
    TagScanner(HoledText(source, emptyMap()))
        .tags()
        .values
        .filterNot(ScannedTag::closing)
        .flatMapTo(linkedSetOf()) { tag -> setOf(tag.lookup) + tag.richArguments().flatMap(::tagsIn) }

/** The arguments that hold MiniMessage themselves. */
private fun ScannedTag.richArguments(): List<String> =
    when (lookup) {
        EMBED_TAG -> {
            arguments.take(1)
        }

        "hover" -> {
            when (arguments.firstOrNull()) {
                "show_text" -> arguments.drop(1).take(1)
                "show_entity" -> arguments.drop(ENTITY_NAME).take(1)
                else -> emptyList()
            }
        }

        in TRANSLATION_TAGS -> {
            arguments.drop(TRANSLATION_TAGS.getValue(lookup).size)
        }

        else -> {
            emptyList()
        }
    }

private fun String.unescaped(): String {
    val dropped = HoledText(this, emptyMap()).escapes { it == ESCAPE || it == TAG_START }
    return filterIndexed { at, _ -> at !in dropped }
}

internal const val RESET = "reset"
private const val ENTITY_NAME = 3
