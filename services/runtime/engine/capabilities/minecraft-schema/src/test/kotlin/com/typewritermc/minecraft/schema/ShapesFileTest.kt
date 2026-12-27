package com.typewritermc.minecraft.schema

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain

private const val HEAD = "releases 1.21.4 26.3\n"

val ShapesFileTest by testSuite {
    test("a component line and its fields say everything the build needs") {
        val shapes =
            parseShapes(
                HEAD +
                    """
                    component tool Tool >=1.21.5 <26.3 "How it breaks blocks."
                      speed speed float[>0..] = `1f` >=1.21.6 "In blocks."
                      sound sound ItemSound ?
                      layers layers list(map(text,int))[..256] ~<26.1 `[string]` "The game differs."
                    """.trimIndent(),
            )
        val tool = shapes.components.single()
        tool.span shouldBe Span(Release(1, 21, 5), Release(26, 3, 0))
        tool.note shouldBe "How it breaks blocks."
        val (speed, sound, layers) = tool.fields
        speed.type shouldBe Type("float", range = Range("0", null, above = true))
        speed.default shouldBe "1f"
        speed.span shouldBe Span(since = Release(1, 21, 6))
        sound.isNullable shouldBe true
        layers.type shouldBe
            Type("list", listOf(Type("map", listOf(Type("text"), Type("int")))), Range(null, "256", above = false))
        layers.deviations shouldBe listOf(Deviation(Span(before = Release(26, 1, 0)), "[string]", "The game differs."))
    }

    test("a value that was saved under another name keeps both names") {
        val values = "none Trident=spear<1.21.11 Trident=trident>=1.21.11 toot_horn"
        val choice = parseShapes("${HEAD}choice Use a::Use \"How.\"\n  $values").shapes.getValue("Use")
        (choice as Choice).values shouldBe
            listOf(
                ChoiceValue("None", "none", Span()),
                ChoiceValue("Trident", "spear", Span(before = Release(1, 21, 11))),
                ChoiceValue("Trident", "trident", Span(since = Release(1, 21, 11))),
                ChoiceValue("TootHorn", "toot_horn", Span()),
            )
    }

    test("a line that says something unknown is refused with its number") {
        val failure = shouldThrow<IllegalStateException> { parseShapes(HEAD + "component dye Dye \"The dye.\"\n  * color DyeColor maybe") }
        failure.message shouldContain "Line 3"
        failure.message shouldContain "maybe"
    }

    test("one name never stands for two shapes") {
        val twice = HEAD + "record A a::A \"One.\"\n  x x int\nrecord A a::B \"Two.\"\n  x x int"
        shouldThrow<IllegalStateException> { parseShapes(twice) }.message shouldContain "`A` is described twice"
    }
}
