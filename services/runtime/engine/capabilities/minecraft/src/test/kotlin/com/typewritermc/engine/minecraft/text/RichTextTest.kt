package com.typewritermc.engine.minecraft.text

import com.typewritermc.engine.minecraft.text.RichTextFormulas.interpolate
import com.typewritermc.engine.minecraft.text.RichTextFormulas.template
import com.typewritermc.engine.minecraft.text.RichTextPart.Embedded
import com.typewritermc.engine.minecraft.text.RichTextPart.Literal
import com.typewritermc.engine.minecraft.text.RichTextPart.Markup
import com.typewritermc.types.Color
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

// What a template refuses, and what it leaves as written. That its values stay values is proven against MiniMessage's
// own parser, where Paper's rich text is tested.

val RichTextTest by testSuite {
    test("text without holes, and every tag no value touches, stays exactly as written") {
        val written = "<RED>a</red> <hover:show_text:\"it's\">b < c \\<d>"
        template(listOf(Markup(written))) shouldBe RichText(written)
        template(listOf(Markup("<Red><font:a:b>"), Literal("x"), Markup("</font>"))) shouldBe RichText("<Red><font:a:b>x</font>")
    }

    test("a colour enters by its number, with its transparency only when it has any") {
        Color(0xFFFF8800u).interpolate() shouldBe Literal("#ff8800")
        Color(0x0AFF8800u).interpolate() shouldBe Literal("#ff88000a")
    }

    test("a value that does not suit its tag is refused with what the tag takes") {
        for ((before, value, after, reason) in listOf(
            Refusal("<color:", "red:bold", ">", "is not a colour"),
            Refusal("<", "bold", ">", "only a colour can name a tag"),
            Refusal("<gradient:red:", "loud", ">", "is not a colour or a number"),
            Refusal("<font:", "Ferry Sign", ">", "is not a key"),
            Refusal("<click:", "open_file", ":x>", "is not a click action"),
            Refusal("<click:run_command:'/warp ", "dock now", "'>", "is not one word"),
            Refusal("<click:run_command:'/kill ", "@e", "'>", "is not one word"),
            Refusal("<click:run_command:'/say \"", "a\nb", "\"'>", "must stay on one line"),
            Refusal("<click:run_command:'", "/op", " Ann'>", "cannot choose which command runs"),
            Refusal("<click:open_url:'", "javascript:alert(1)", "'>", "is not a web address"),
            Refusal("<click:open_url:'https://", "evil.example/", ".ferry.example'>", "cannot be part of the name of a site"),
            Refusal("<hover:show_item:stone:", "0", ">", "is not a whole number"),
            Refusal("<selector:", "@a", ">", "A value cannot stand in part 1 of `<selector>`"),
            Refusal("<unknown:", "a", ">", "A value cannot stand in part 1 of `<unknown>`"),
        )) {
            withClue("$before$value$after") {
                shouldThrow<IllegalArgumentException> {
                    template(listOf(Markup(before), Literal(value), Markup(after)))
                }.message shouldContain reason
            }
        }
    }

    test("formatted text cannot stand where a tag takes plain text") {
        shouldThrow<IllegalArgumentException> {
            template(listOf(Markup("<color:"), Embedded(RichText("red")), Markup(">")))
        }.message shouldContain "Formatted text cannot be a colour"
    }

    test("an old colour code is refused wherever it comes from, and never dropped") {
        shouldThrow<IllegalArgumentException> { RichText("§cred") }.message shouldContain "§"
        for (before in listOf("a ", "<insert:", "<click:copy_to_clipboard:")) {
            withClue(before) {
                shouldThrow<IllegalArgumentException> {
                    template(listOf(Markup(before), Literal("Ann §cred"), Markup(">")))
                }.message shouldContain "`Ann §cred`"
            }
        }
    }
}

private data class Refusal(
    val before: String,
    val value: String,
    val after: String,
    val reason: String,
)
