package com.typewritermc.minecraft.schema

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.collections.shouldBeUnique
import io.kotest.matchers.collections.shouldNotBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

// That the sources compile and keep every value is proven where they are used. These are the parts nobody sees there.

private val ID = Regex("@TypewriterType\\(id = \"([^\"]*)\"\\)")

private fun sources(
    kind: String,
    vararg lines: String,
): String = sources(kind, parseShapes("releases 1.21.4 26.3\n" + lines.joinToString("\n"))).values.joinToString("\n")

val SourcesTest by testSuite {
    test("every generated type has an id of its own in the form of a version 7 id") {
        val written = sources("records", parseShapes(PinnedInputs.shapes)).values.joinToString("\n")
        val ids = ID.findAll(written).map { it.groupValues[1] }.toList()
        ids.shouldNotBeEmpty()
        ids.shouldBeUnique()
        ids.filterNot { it.matches(Regex("[0-9a-f]{12}7[0-9a-f]{3}8[0-9a-f]{15}")) } shouldBe emptyList()
    }

    test("a creator reads what a component and each case mean where they choose one") {
        val written =
            sources(
                "records",
                "variants Shown minecraft:shown a::Shown \"How it shows.\"",
                "  case Hidden hidden \"Not at all.\" icon=mdi:eye-off",
                "component glow Glow \"It lights up.\" icon=mdi:lamp",
            )
        written shouldContain "@TypewriterDisplay(description = \"Not at all.\", icon = \"mdi:eye-off\")\n    data object Hidden"
        written shouldContain "@TypewriterDisplay(description = \"It lights up.\", icon = \"mdi:lamp\")\ndata object Glow"
    }

    test("a field only some releases have is left out of the others and reported there") {
        val shapes = arrayOf("component tool Tool \"A tool.\"", "  speed maxSpeed float[>0..] = `1f` >=1.21.6")
        sources("records", *shapes).let {
            it shouldContain "maxSpeed.requireDecimal(\"max speed\", above = 0f)"
            it shouldContain "only(\"max speed\", maxSpeed != 1f, version, since = GameVersion(1, 21, 6))"
        }
        sources("adapters", *shapes) shouldContain "put(\"speed\", DecimalCodec, value.maxSpeed, since = GameVersion(1, 21, 6))"
    }

    test("a field the game needs in only some releases can be missing, and is asked for there") {
        val written = sources("records", "component tool Tool \"A tool.\"", "  palette palette text >=26.3")
        written shouldContain "val palette: String? = null,"
        written shouldContain "needed(\"palette\", palette != null, version, since = GameVersion(26, 3))"
    }

    test("a set only some releases have counts as said once it holds something") {
        val written = sources("records", "component tool Tool \"A tool.\"", "  tests tests tests = `emptySet()` >=26.3")
        written shouldContain "only(\"tests\", tests.isNotEmpty(), version, since = GameVersion(26, 3))"
    }

    test("a choice the game saves by number says so to its codec") {
        val written = sources("adapters", "choice Copy a::Copy number \"How often.\"", "  Original=0 Tattered=3")
        written shouldContain "ChoiceCodec<Copy>(listOf("
        written shouldContain "), isNumbered = true)"
    }

    test("an item deep inside a component is found by its place") {
        val written =
            sources(
                "records",
                "record Side a::Side \"A side.\"",
                "  item item item ?",
                "component box Box \"A box.\"",
                "  * sides list(Side)",
            )
        written shouldContain "copy(item = item?.let { change(\"item\", it) })"
        written shouldContain "copy(sides = sides.mapIndexed { index, each -> each.mapHeld(inside(\"\$index\", change)) })"
    }
}
