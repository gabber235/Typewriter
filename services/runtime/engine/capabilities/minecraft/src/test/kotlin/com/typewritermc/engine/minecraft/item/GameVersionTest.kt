package com.typewritermc.engine.minecraft.item

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeSorted
import io.kotest.matchers.shouldBe

val GameVersionTest by testSuite {
    test("releases order by their numbers across the change of numbering") {
        listOf("1.21.4", "1.21.9", "1.21.10", "1.21.11", "26.1.1", "26.2", "26.3").map(GameVersion::parse).shouldBeSorted()
    }

    test("a release without a third number is its first") {
        GameVersion.parse("26.3") shouldBe GameVersion.parse("26.3.0")
        GameVersion.parse("26.3").toString() shouldBe "26.3"
    }

    test("what is not a release is refused with its text") {
        listOf("", "26", "1.21.4-rc1", "25w14a", "1.21.4.2", "1.99999999999").forEach { written ->
            withClue(written) {
                shouldThrow<IllegalArgumentException> { GameVersion.parse(written) }.message shouldBe
                    "`$written` is not a Minecraft release such as `1.21.4` or `26.3`."
            }
        }
    }

    test("an availability includes its first release and excludes the one that removed it") {
        val availability = Availability(since = GameVersion(1, 21, 5), before = GameVersion(26, 1))
        (GameVersion(1, 21, 4) in availability) shouldBe false
        (GameVersion(1, 21, 5) in availability) shouldBe true
        (GameVersion(1, 21, 11) in availability) shouldBe true
        (GameVersion(26, 1) in availability) shouldBe false
    }
}
