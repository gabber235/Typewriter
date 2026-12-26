package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.text.NEWER_TAGS
import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.minecraft.text.styled
import com.typewritermc.presentation.StyledTextRun
import com.typewritermc.types.Color
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import net.kyori.adventure.text.Component
import net.kyori.adventure.text.TextComponent
import net.kyori.adventure.text.format.TextDecoration
import net.kyori.adventure.text.minimessage.Context
import net.kyori.adventure.text.minimessage.MiniMessage
import net.kyori.adventure.text.minimessage.tag.Tag
import net.kyori.adventure.text.minimessage.tag.resolver.ArgumentQueue
import net.kyori.adventure.text.minimessage.tag.resolver.TagResolver

/** The part of a component the preview shows. Only the game knows the text of what is not a text component. */
private fun Component.previewed(): StyledTextRun {
    fun has(decoration: TextDecoration) = style().decoration(decoration) == TextDecoration.State.TRUE
    return StyledTextRun(
        text = (this as? TextComponent)?.content().orEmpty(),
        color = color()?.let { Color(0xFF000000u or it.value().toUInt()) },
        bold = has(TextDecoration.BOLD),
        italic = has(TextDecoration.ITALIC),
        underlined = has(TextDecoration.UNDERLINED),
        strikethrough = has(TextDecoration.STRIKETHROUGH),
        obfuscated = has(TextDecoration.OBFUSCATED),
        placeholder = this !is TextComponent,
    )
}

/** Runs the preview tells apart as text and style, so a click between two equal ones does not split them. */
private fun List<StyledTextRun>.joined(): List<StyledTextRun> =
    fold(emptyList()) { joined, run ->
        val last = joined.lastOrNull()
        if (last != null && !run.placeholder && last.copy(text = "") == run.copy(text = "")) {
            joined.dropLast(1) + run.copy(text = last.text + run.text)
        } else {
            joined + run
        }
    }

/** The tags of an Adventure from before the [NEWER_TAGS]. */
private object OlderTags : TagResolver {
    override fun resolve(
        name: String,
        arguments: ArgumentQueue,
        context: Context,
    ): Tag? = if (name in NEWER_TAGS) null else TagResolver.standard().resolve(name, arguments, context)

    override fun has(name: String): Boolean = name !in NEWER_TAGS && TagResolver.standard().has(name)
}

/** The panel previews rich text without Adventure, so its reading must be Adventure's. */
val RichTextPreviewTest by testSuite {
    val written =
        listOf(
            "plain <red>red <b>bold</b> red</red> plain",
            "<bold:false>a<!b>b</!b><i>c<em>d<st>e<u>f<obf>g",
            "<color:gold>a</color><c:#12ab34>b</c><grey>c<dark_grey>d",
            "<red>a<reset>b",
            "<red>a</blue>b</red>c</red>d",
            "<unknown>a</unknown><color:nothing>b<click>c",
            "a\\<red>b\\\\<red>c",
            "1 < 2 <<red>x",
            "<gradient>hello</gradient> <gradient:red:#00ff00:blue>a longer text",
            "<gradient:red:blue:0.4>phase</gradient><gradient:red:blue:-0.3>back",
            "<gradient:red:blue>a<b>b<green>cd</green></b>e<gradient:gold:aqua>fg</gradient>h",
            "<gradient:red:blue>a<embed:'<bold>b<red>c'>d",
            "<gradient:red:blue>a<embed:'<i>b<embed:\"<bold>c<red>d\">e'>f",
            "<gradient:red:blue>a<embed:'<gradient:gold:aqua>bc'>d",
            "<gradient:red:blue>x",
            "<gradient:red>one colour",
            "<rainbow>every colour</rainbow><rainbow:!>back</rainbow><rainbow:3>on</rainbow><rainbow:!7>both",
            "<transition:red:blue:0.25>a</transition><transition:red:green:blue:-0.4>b",
            "<hover:show_text:'<red>tip'>a</hover><click:run_command:'/a'>b</click><font:uniform>c",
            "<insert:x>a</insert><shadow:red>b</shadow><!shadow>c",
            "a<br>b<newline>c",
            "<yellow><key:key.jump>a</key>b <lang:item.stick> <lang_or:a.b:'c'>",
            "<gradient:red:blue>ab<key:key.jump>cd",
            "<gradient:red:blue>a<red><key:key.jump></red>b",
            "<gradient:red:blue>a<gradient:gold:aqua>b<key:key.jump>c</gradient>d",
            "<rainbow>a<lang:item.stick>b",
            "<score:Ann:coins> <selector:@p>",
            "<red/>a<bold/>b",
            "<RED>a</red><Bold>b",
        )

    for (text in written) {
        test("the preview of $text shows what Adventure does") {
            val shown = RichText(text).toComponent().runs().map(Component::previewed)
            val previewed = RichText(text).styled().runs.map { if (it.placeholder) it.copy(text = "") else it }

            withClue(text) { previewed.joined() shouldBe shown.joined() }
        }
    }

    test("a preview for a server without the newer tags shows what its Adventure does") {
        val older = MiniMessage.builder().tags(OlderTags).build()
        for (text in listOf("<red>a<sprite:block/stone>b", "<gradient:red:blue>a<head:Ann>b</head>c", "<sprite>a<b><head:Ann>")) {
            val shown = older.deserialize(text).runs().map(Component::previewed)

            withClue(text) { RichText(text).styled(NEWER_TAGS).runs.joined() shouldBe shown.joined() }
        }
    }
}
