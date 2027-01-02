package com.typewritermc.engine.minecraft.text

import com.typewritermc.capability.ServerSaid
import com.typewritermc.presentation.StyledText
import com.typewritermc.presentation.StyledTextRun
import com.typewritermc.types.Color
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import skirout.editor.v1.presentation.MarkupLook

private val RED = Color(0xFFFF5555u)
private val BLUE = Color(0xFF5555FFu)

private val SPRITE = RichText("Hi <sprite:x>")
private val NEW = ServerSaid("Survival", TextFormatFacts(emptySet()))
private val OLD = ServerSaid("Dungeons", TextFormatFacts(NEWER_TAGS))
private val SILENT = ServerSaid<TextFormatFacts>("Lobby", null)

/** The lines a creator reads, with what the game fills in between brackets. */
private fun StyledText.lines(): List<String> = runs.joinToString("") { if (it.placeholder) "[${it.text}]" else it.text }.lines()

/** What a creator sees of rich text without a game. The Paper tests compare the same reading with Adventure's own. */
val RichTextPreviewTest by testSuite {
    fun runs(text: String) = RichText(text).styled().runs

    test("colours and decorations apply to the text inside their tags") {
        runs("a <red>b <b>c</b></red><#5555FF>d") shouldBe
            listOf(
                StyledTextRun("a "),
                StyledTextRun("b ", RED),
                StyledTextRun("c", RED, bold = true),
                StyledTextRun("d", BLUE),
            )
    }

    test("what MiniMessage shows as text stays text") {
        for (text in listOf("<unknown>", "<color:nothing>", "a </red>", "1 < 2", "<red")) {
            withClue(text) { runs(text) shouldBe listOf(StyledTextRun(text)) }
        }
        runs("\\<red>") shouldBe listOf(StyledTextRun("<red>"))
    }

    test("a gradient colours each letter, and a colour inside it wins") {
        runs("<gradient:#000000:#0000FF>a<red>b</red>c") shouldBe
            listOf(
                StyledTextRun("a", Color(0xFF000000u)),
                StyledTextRun("b", RED),
                StyledTextRun("c", Color(0xFF0000FFu)),
            )
    }

    test("a field shows the tags it can while they are written") {
        listOf("red", "b", "gradient", "reset", "obf", "glod").map(WRITTEN_LOOKS::get) shouldBe
            listOf(
                MarkupLook.ColorWrapper(RED.argb.toLong()),
                MarkupLook.BOLD,
                MarkupLook.GIVEN_COLORS,
                MarkupLook.PLAIN,
                MarkupLook.UNSEEN,
                null,
            )
    }

    test("a gradient counts what the game fills in as one letter") {
        runs("<gradient:#000000:#0000FF>a<key:key.jump>b") shouldBe
            listOf(
                StyledTextRun("a", Color(0xFF000000u)),
                StyledTextRun("key.jump", Color(0xFF000080u), placeholder = true),
                StyledTextRun("b", Color(0xFF0000FFu)),
            )
    }

    test("a tag a server does not know is text there, also in an embedded text") {
        val old = setOf("sprite")
        RichText("<red>a<sprite:x><head:Ann>").styled(old).runs shouldBe
            listOf(StyledTextRun("a<sprite:x>", RED), StyledTextRun("Ann", RED, placeholder = true))
        RichText("<embed:'<red><sprite:x>'>").styled(old).runs shouldBe listOf(StyledTextRun("<sprite:x>", RED))
    }

    test("a text every version shows the same needs no word about servers") {
        for (servers in listOf(null, emptyList(), listOf(NEW, OLD, SILENT))) {
            RichText("<red>a").preview(servers) shouldBe RichText("<red>a").styled()
            // A preview shows no hover, so a tag in one changes nothing.
            RichText("<hover:show_text:'<head:Ann>'>a").preview(servers) shouldBe StyledText(listOf(StyledTextRun("a")))
        }
    }

    test("servers that all show a text the same way give that one look") {
        SPRITE.preview(listOf(NEW)) shouldBe SPRITE.styled()
        SPRITE.preview(listOf(OLD, OLD.copy(server = "Arena"))).runs shouldBe listOf(StyledTextRun("Hi <sprite:x>"))
        // Only a tag the text uses can make a difference.
        SPRITE.preview(listOf(NEW, ServerSaid("Arena", TextFormatFacts(setOf("head"))))) shouldBe SPRITE.styled()
    }

    test("servers that show a text differently each have their look, by name") {
        SPRITE.preview(listOf(NEW, OLD, NEW.copy(server = "Arena"))).lines() shouldBe
            listOf("On Survival, Arena:", "Hi [x]", "On Dungeons:", "Hi <sprite:x>")
    }

    test("without a report both looks show, and why nobody can tell which") {
        val both = listOf("With a newer version:", "Hi [x]", "With an older version:", "Hi <sprite:x>")
        SPRITE.preview(null).lines() shouldBe listOf("Checking how each server shows this message.") + both
        SPRITE.preview(emptyList()).lines() shouldBe listOf("No servers yet. Here are two ways the message could look.") + both
        SPRITE.preview(listOf(SILENT)).lines() shouldBe listOf("Waiting for Lobby. Either preview could apply.") + both
        SPRITE.preview(listOf(SILENT, OLD)).lines() shouldBe
            listOf("On Dungeons:", "Hi <sprite:x>", "Waiting for Lobby. Either preview could apply.") + both
    }

    test("an embedded text keeps its open tags to itself") {
        runs("<embed:'<red>a'>b") shouldBe listOf(StyledTextRun("a", RED), StyledTextRun("b"))
    }

    test("what only the game can show is marked instead of guessed") {
        runs("<red>Press <key:key.jump>") shouldBe
            listOf(StyledTextRun("Press ", RED), StyledTextRun("key.jump", RED, placeholder = true))
    }
}
