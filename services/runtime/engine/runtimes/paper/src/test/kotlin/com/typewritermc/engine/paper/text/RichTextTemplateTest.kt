package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.text.RichText
import com.typewritermc.engine.minecraft.text.RichTextFormulas
import com.typewritermc.engine.minecraft.text.RichTextPart
import com.typewritermc.engine.minecraft.text.RichTextPart.Embedded
import com.typewritermc.engine.minecraft.text.RichTextPart.Literal
import com.typewritermc.engine.minecraft.text.RichTextPart.Markup
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import net.kyori.adventure.text.Component
import net.kyori.adventure.text.event.ClickEvent
import net.kyori.adventure.text.event.HoverEvent
import net.kyori.adventure.text.format.NamedTextColor
import net.kyori.adventure.text.format.TextDecoration
import kotlin.random.Random

// The templates build MiniMessage in the Minecraft capability; the parser that has to agree with them ships with Paper.

private fun shown(vararg parts: RichTextPart): Component = RichTextFormulas.template(parts.toList()).toComponent().meaning()

/** The template [source] with [value] at each `$`. */
private fun filled(
    source: String,
    value: RichTextPart,
): Component {
    val texts = source.split('$')
    return shown(*texts.flatMapIndexed { index, text -> listOfNotNull(value.takeIf { index > 0 }, Markup(text)) }.toTypedArray())
}

val RichTextTemplateTest by testSuite {
    test("whatever a plain value holds, it is only text where its hole stands") {
        val random = Random(SEED)
        val signs = listOf("<", ">", "</", "\\", "'", "\"", ":", "/", " ", "'>", "\n")
        val pieces = signs + listOf("red", "reset", "<red>", "</gold>", "<reset>", "a")
        val templates: List<Pair<String, (String) -> Component>> =
            listOf(
                "<gold>$</gold>!" to { Component.textOfChildren(Component.text(it, NamedTextColor.GOLD), Component.text("!")) },
                "1 < $ <gold>it's</gold>" to {
                    Component.textOfChildren(Component.text("1 < $it "), Component.text("it's", NamedTextColor.GOLD))
                },
                "C:\\$" to { Component.text("C:\\$it") },
                "<lang:it's>$" to { Component.textOfChildren(Component.translatable("it's"), Component.text(it)) },
                "<hover:show_text:'<gold>$'>tip" to {
                    Component.text("tip").hoverEvent(HoverEvent.showText(Component.text(it, NamedTextColor.GOLD)))
                },
                "<hover:show_text:$>tip" to { Component.text("tip").hoverEvent(HoverEvent.showText(Component.text(it))) },
                "<insert:$>x" to { Component.text("x").insertion(it) },
                "<click:copy_to_clipboard:\"$\">x" to { Component.text("x").clickEvent(ClickEvent.copyToClipboard(it)) },
                "<lang:ferry.fare:$>" to { Component.translatable("ferry.fare", Component.text(it)) },
            )
        repeat(VALUES) {
            val value = List(random.nextInt(1, 7)) { pieces.random(random) }.joinToString("")
            for ((source, expected) in templates) {
                withClue("$source with $value") { filled(source, Literal(value)) shouldBe expected(value).meaning() }
            }
        }
    }

    test("formatted text keeps its formatting and ends with it, also when it resets or leaves a tag open") {
        for (inner in listOf("<red>a", "a<reset>b", "</gold>a<blue>'\"b", "a\\")) {
            withClue(inner) {
                val value =
                    Component
                        .text()
                        .color(NamedTextColor.GOLD)
                        .append(RichText(inner).toComponent())
                        .build()
                filled("<gold>$</gold>!", Embedded(RichText(inner))) shouldBe Component.textOfChildren(value, Component.text("!")).meaning()
                filled("<hover:show_text:'$'>tip", Embedded(RichText(inner))) shouldBe
                    Component.text("tip").hoverEvent(HoverEvent.showText(RichText(inner).toComponent())).meaning()
            }
        }
        val nested = RichTextFormulas.template(listOf(Markup("<bold>"), Embedded(RichText("<red>it's \"a\"")), Markup("</bold>b")))
        filled("<gold>$!", Embedded(nested)) shouldBe
            Component
                .textOfChildren(
                    Component.text("it's \"a\"", NamedTextColor.RED, TextDecoration.BOLD),
                    Component.text("b!", NamedTextColor.GOLD),
                ).meaning()
    }

    test("a value colours a tag, and names one with the tag that closes it") {
        for (source in listOf("<$>a</$>b", "<color:$>a</color>b", "<c:'$'>a</c>b")) {
            withClue(source) {
                filled(source, Literal("red")) shouldBe
                    Component.textOfChildren(Component.text("a", NamedTextColor.RED), Component.text("b")).meaning()
            }
        }
    }

    test("a value is one argument of the command or address a click holds") {
        fun click(
            source: String,
            value: String,
        ) = filled("<click:$source>x", Literal(value)).clickEvent()

        click("run_command:/warp $ now", "dock-2") shouldBe ClickEvent.runCommand("/warp dock-2 now")
        click("run_command:'/msg Ann \"$\"'", "it's \"a\" \\") shouldBe ClickEvent.runCommand("/msg Ann \"it's \\\"a\\\" \\\\\"")
        click("open_url:https://ferry.example/fares?for=$", "a&b=/c d") shouldBe
            ClickEvent.openUrl("https://ferry.example/fares?for=a%26b%3D%2Fc%20d")
        click("open_url:$", "https://ferry.example/a?b") shouldBe ClickEvent.openUrl("https://ferry.example/a?b")
    }
}

private const val SEED = 10
private const val VALUES = 400
