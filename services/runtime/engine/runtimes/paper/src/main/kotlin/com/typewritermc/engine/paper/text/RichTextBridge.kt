package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.text.EMBED_TAG
import com.typewritermc.engine.minecraft.text.NEWER_TAGS
import com.typewritermc.engine.minecraft.text.RichText
import net.kyori.adventure.text.Component
import net.kyori.adventure.text.TextComponent
import net.kyori.adventure.text.format.Style
import net.kyori.adventure.text.minimessage.MiniMessage
import net.kyori.adventure.text.minimessage.tag.Tag
import net.kyori.adventure.text.minimessage.tag.resolver.TagResolver
import net.kyori.adventure.text.serializer.plain.PlainTextComponentSerializer

// Rich text is the MiniMessage a creator reads and writes, and a component is what the game shows. A component from the
// game becomes rich text only when reading that text again gives the same component, so a copy never loses anything.

/** The component the game shows for this rich text. A tag this server does not know shows as the text it is. */
fun RichText.toComponent(): Component = reader.deserialize(text)

/** The newer tags that a server whose rich text has [known] shows as text. */
internal fun unknownTags(known: TagResolver = tags): Set<String> = NEWER_TAGS.filterNotTo(mutableSetOf(), known::has)

/** What a component of the game is as rich text. */
sealed interface CopiedText {
    data class Exact(
        val text: RichText,
    ) : CopiedText

    /** MiniMessage cannot say everything the component holds. The [reason] is for the creator who copied it. */
    data class Refused(
        val reason: String,
    ) : CopiedText
}

/** This component as the shortest rich text that shows exactly the same. */
fun Component.toRichText(): CopiedText {
    val meaning = meaning()
    val exact =
        listOf({ withGradients() }, { writer.serialize(meaning) }, { writer.serialize(tidied()) }, { writer.serialize(this) })
            // MiniMessage throws for a component it cannot write, such as one with a `§` in its text.
            .mapNotNull { write -> runCatching { RichText(write()) }.getOrNull() }
            .distinct()
            .filter { it.means(meaning) }
            .minByOrNull { it.text.length }
    return if (exact == null) CopiedText.Refused(refusal()) else CopiedText.Exact(exact)
}

private fun RichText.means(meaning: Component): Boolean = runCatching { toComponent().meaning() == meaning }.getOrDefault(false)

/** Names the first part of this component that has no rich text. */
private fun Component.refusal(): String {
    val part = runs().firstOrNull { run -> !runCatching { RichText(writer.serialize(run)).means(run.meaning()) }.getOrDefault(false) }
    val shown = part?.let(plain::serialize).orEmpty().take(SHOWN_LENGTH)
    return when {
        '§' in shown -> "The text `$shown` holds old `§` codes, which rich text cannot hold."
        shown.isBlank() -> "This text holds something rich text cannot write, so copying it would lose it."
        else -> "`$shown` holds something rich text cannot write, so copying it would lose it."
    }
}

/** This component with a `<gradient>` for each stretch of text whose colours are exactly one from its first to its last. */
private fun Component.withGradients(): String {
    val runs = runs()
    return buildString {
        var at = 0
        while (at < runs.size) {
            val base = runs[at].style().color(null)
            val length = runs.drop(at).takeWhile { it is TextComponent && it.color() != null && it.style().color(null) == base }.size
            val gradient = if (length < SHORTEST_GRADIENT) null else gradient(runs.subList(at, at + length), base)
            append(gradient ?: closedWriter.serialize(runs[at]))
            at += if (gradient == null) 1 else length
        }
    }
}

/** The gradient that colours [runs] exactly, in their shared [base] style, or null when none does. */
private fun gradient(
    runs: List<Component>,
    base: Style,
): String? {
    val text = runs.joinToString("") { (it as TextComponent).content() }
    val colours = listOf(runs.first(), runs.last()).joinToString(":") { it.color().toString() }
    val written = "<gradient:$colours>${closedWriter.serialize(Component.text(text))}</gradient>"
    if (reader.deserialize(written).runs() != runs.map { it.style(Style.style(it.color())) }) return null
    val (before, after) = closedWriter.serialize(Component.text(STAND_IN, base)).split(STAND_IN).takeIf { it.size == 2 } ?: return null
    return before + written + after
}

private val tags: TagResolver =
    TagResolver.resolver(
        TagResolver.standard(),
        TagResolver.resolver(EMBED_TAG) { arguments, context ->
            Tag.selfClosingInserting(context.deserialize(arguments.popOr("`<$EMBED_TAG>` needs a rich text").value()).withTextApart())
        },
    )

/**
 * This component with no text beside children in one part. A tag that colours letter by letter, such as a gradient around
 * an embedded text, replaces a part that has text and drops its style from the children.
 */
private fun Component.withTextApart(): Component {
    val children = children().map(Component::withTextApart)
    if (this !is TextComponent || content().isEmpty() || children.isEmpty()) return children(children)
    return Component.text("", style()).children(listOf(Component.text(content())) + children)
}

private val reader: MiniMessage = MiniMessage.builder().tags(tags).build()

private val writer: MiniMessage = MiniMessage.miniMessage()

/** Writes every closing tag, so what it wrote can stand before other text. */
private val closedWriter: MiniMessage = MiniMessage.builder().strict(true).build()

private val plain = PlainTextComponentSerializer.plainText()

private const val SHOWN_LENGTH = 40
private const val SHORTEST_GRADIENT = 3

/** Marks where text goes in a style. A style whose hover holds it too just gets no gradient. */
private const val STAND_IN = "\uE000"
