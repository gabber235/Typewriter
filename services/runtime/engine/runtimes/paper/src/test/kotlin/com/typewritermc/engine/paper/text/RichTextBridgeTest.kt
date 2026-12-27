package com.typewritermc.engine.paper.text

import com.typewritermc.engine.minecraft.text.RichText
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import net.kyori.adventure.key.Key
import net.kyori.adventure.text.Component
import net.kyori.adventure.text.TranslationArgument
import net.kyori.adventure.text.event.ClickEvent
import net.kyori.adventure.text.event.HoverEvent
import net.kyori.adventure.text.format.NamedTextColor
import net.kyori.adventure.text.format.ShadowColor
import net.kyori.adventure.text.format.TextColor
import net.kyori.adventure.text.format.TextDecoration

val RichTextBridgeTest by testSuite {
    fun text(
        content: String,
        colour: TextColor? = null,
    ): Component = Component.text(content, colour)

    test("a copied component is written short: joined runs, no style twice, and a colour by its name") {
        for ((component, written) in listOf(
            Component.textOfChildren(text("Fer", NamedTextColor.RED), text("ry", NamedTextColor.RED)) to "<red>Ferry",
            text("a", NamedTextColor.RED).append(text("b", NamedTextColor.RED)) to "<red>ab",
            text("a", TextColor.color(0xFF5555)) to "<red>a",
            text("a", TextColor.color(0xFF5556)) to "<#FF5556>a",
            text("<red> \\<b>") to "\\<red> \\\\\\<b>",
        )) {
            withClue(written) { component.toRichText() shouldBe CopiedText.Exact(RichText(written)) }
        }
    }

    test("a copied component reads back with everything it held") {
        val item = Key.key("minecraft:stone")
        for (component in listOf(
            text("up").decoration(TextDecoration.ITALIC, false),
            text("a").decorate(TextDecoration.BOLD).append(text("b").decoration(TextDecoration.BOLD, false)),
            text("font").font(Key.key("ferry:sign")).shadowColor(ShadowColor.shadowColor(0x40102030)),
            text("ask").clickEvent(ClickEvent.suggestCommand("/warp 'the \"dock\"'")).insertion("a:'b'"),
            text("item").hoverEvent(HoverEvent.showItem(item, 3)),
            text("tip")
                .hoverEvent(HoverEvent.showText(text("a ").append(text("b", NamedTextColor.AQUA))))
                .append(text(" more", NamedTextColor.RED)),
            Component.translatable("ferry.fare", text("Ann", NamedTextColor.RED), text("<5>")),
            Component.translatable("ferry.fare").fallback("Fare"),
            Component.keybind("key.jump"),
            Component.score("Ann", "coins"),
            Component.selector("@p", text(", ")),
            Component.storageNBT("ferry.fares", true, text(", ", TextColor.color(0xFF5555)), Key.key("ferry:data")),
            text("one\ntwo"),
        )) {
            withClue(component) {
                val copied = component.toRichText().shouldBeInstanceOf<CopiedText.Exact>()
                copied.text.toComponent().meaning() shouldBe component.meaning()
            }
        }
    }

    test("a number in a translation is copied as the text the game shows for it") {
        Component.translatable("ferry.fare", TranslationArgument.numeric(5)).toRichText() shouldBe
            CopiedText.Exact(RichText("<lang:ferry.fare:'5'>"))
    }

    test("letters coloured exactly as a gradient are copied as that gradient, and any other colours stay as they are") {
        fun letters(source: String) = RichText(source).toComponent().meaning()
        val written = "<bold><gradient:red:#0000FF>The ferry</gradient></bold> leaves"
        letters(written).toRichText() shouldBe CopiedText.Exact(RichText(written))

        val other =
            Component.textOfChildren(
                text("a", NamedTextColor.RED),
                text("b", NamedTextColor.GREEN),
                text("c", NamedTextColor.BLUE),
            )
        other.toRichText() shouldBe CopiedText.Exact(RichText("<red>a</red><green>b</green><blue>c"))
    }

    test("a component rich text cannot write is refused by the part that has no rich text") {
        Component.textOfChildren(text("fine "), text("§cold", NamedTextColor.RED)).toRichText() shouldBe
            CopiedText.Refused("The text `§cold` holds old `§` codes, which rich text cannot hold.")
    }
}
