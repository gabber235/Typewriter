package com.typewritermc.engine.minecraft.space

import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe

val WorldTest by testSuite {
    test("a key without a namespace is the same world as its full minecraft key") {
        World.of("overworld") shouldBe World("minecraft:overworld")
        World.of("minecraft:overworld") shouldBe World("minecraft:overworld")
    }

    test("a custom namespace and a nested path are kept") {
        World.of("myserver:arenas/north_1").key shouldBe "myserver:arenas/north_1"
    }

    test("a key Minecraft would refuse is refused with the text that was written") {
        listOf("", "My World", "Minecraft:overworld", "a:b:c", "myserver:", ":arena").forEach { written ->
            withClue(written) {
                shouldThrow<IllegalArgumentException> { World.of(written) }.message shouldBe
                    "`$written` is not a world key. Write one such as `minecraft:overworld`, in lower case."
            }
        }
    }

    test("a world is only ever held under its full key") {
        shouldThrow<IllegalArgumentException> { World("overworld") }.message shouldBe
            "`overworld` is not a full world key such as `minecraft:overworld`."
    }
}
