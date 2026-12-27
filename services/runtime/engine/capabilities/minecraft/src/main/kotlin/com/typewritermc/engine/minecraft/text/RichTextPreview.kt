package com.typewritermc.engine.minecraft.text

import com.typewritermc.capability.RealmCapabilities
import com.typewritermc.capability.RealmCapability
import com.typewritermc.capability.RealmComputationContext
import com.typewritermc.capability.ServerSaid
import com.typewritermc.presentation.StyledText
import com.typewritermc.presentation.StyledTextRun
import com.typewritermc.types.Color

/** Shows rich text in the panel, where no game is. */
@RealmCapabilities
class RichTextCapabilities {
    /** How [text] looks to a player on the servers of the realm, by what each of them last reported. */
    @RealmCapability.Computation
    context(context: RealmComputationContext)
    suspend fun previewRichText(text: RichText): StyledText = text.preview(context.serversOn(TextFormats, MINI_MESSAGE))
}

/**
 * How this text looks on [servers], which are null while nobody knows them. When it does not look the same on all of them,
 * each look follows the names of its servers. A server that said nothing could show either the newest or the oldest look,
 * so then both are here, with why.
 */
internal fun RichText.preview(servers: List<ServerSaid<TextFormatFacts>>?): StyledText {
    val newest = styled()
    val oldest = styled(NEWER_TAGS)
    if (newest == oldest) return newest
    val (told, silent) = servers.orEmpty().partition { it.fact != null }
    val looks = told.groupBy({ styled(it.fact?.unknownTags.orEmpty()) }, { it.server })
    if (silent.isEmpty() && looks.size == 1) return looks.keys.single()
    val parts = looks.map { (look, names) -> listOf(remark("On ${names.joinToString()}:")) + look.runs }
    val why =
        when {
            servers == null -> "Typewriter is still reading what the servers can show."
            servers.isEmpty() -> "This realm has no game servers yet."
            silent.isEmpty() -> null
            else -> "No word from ${silent.joinToString { it.server }} about what it can show."
        }
    val either =
        why?.let {
            listOf(
                listOf(remark(it), remark("With a newer version:")) + newest.runs,
                listOf(remark("With an older version:")) + oldest.runs,
            )
        }
    return StyledText((parts + either.orEmpty()).reduce { before, part -> before + StyledTextRun("\n") + part })
}

/** A line about the previewed text, in a style that sets it apart. */
private fun remark(line: String) = StyledTextRun("$line\n", REMARK_COLOUR, italic = true)

/**
 * This text as the newest version shows it, or one that does not know the tags in [unknownTags]. Clicks, hovers, fonts,
 * shadows and pride flags are not in it.
 */
fun RichText.styled(unknownTags: Set<String> = emptySet()): StyledText =
    StyledText(RunWriter().also { it.write(readMiniMessage(text, unknownTags), TextStyle()) }.runs)

private class RunWriter {
    val runs = mutableListOf<StyledTextRun>()

    /** The brushes around the text now, which all move along with each character. */
    private val brushes = mutableListOf<Brush>()

    fun write(
        nodes: List<TextNode>,
        style: TextStyle,
    ) {
        for (node in nodes) {
            when (node) {
                is TextNode.Text -> {
                    write(node.content, style)
                }

                is TextNode.Placeholder -> {
                    add(style.run(node.name).copy(placeholder = true))
                    style.brush?.advance()
                }

                is TextNode.Group -> {
                    write(node, style)
                }
            }
        }
    }

    private fun write(
        group: TextNode.Group,
        style: TextStyle,
    ) {
        when (val effect = group.effect) {
            is TagEffect.Style -> {
                write(group.children, effect.change(style))
            }

            is TagEffect.Paint -> {
                val brush = effect.brush(group.children.sumOf(TextNode::length))
                brushes += brush
                write(group.children, style.copy(brush = brush))
                brushes.removeLast()
            }

            is TagEffect.Insert, TagEffect.Reset -> {
                write(group.children, style)
            }
        }
    }

    private fun write(
        text: String,
        style: TextStyle,
    ) {
        text.codePoints().forEach { character ->
            add(style.run(Character.toString(character)))
            brushes.forEach(Brush::advance)
        }
    }

    /** Joins [run] to the one before it when only its text differs. */
    private fun add(run: StyledTextRun) {
        val last = runs.lastOrNull()
        if (last != null && !run.placeholder && last.copy(text = run.text) == run) {
            runs[runs.lastIndex] = last.copy(text = last.text + run.text)
        } else {
            runs += run
        }
    }
}

/** How many characters a brush counts. What the game fills in is one, however long its text becomes. */
private fun TextNode.length(): Int =
    when (this) {
        is TextNode.Text -> content.codePointCount(0, content.length)
        is TextNode.Placeholder -> 1
        is TextNode.Group -> children.sumOf(TextNode::length)
    }

private fun TextStyle.run(text: String) =
    StyledTextRun(text, brush?.let { Color(OPAQUE or it.colour().toUInt()) }, bold, italic, underlined, strikethrough, obfuscated)

private const val OPAQUE = 0xFF000000u
private val REMARK_COLOUR = Color(0xFFAAAAAAu)
