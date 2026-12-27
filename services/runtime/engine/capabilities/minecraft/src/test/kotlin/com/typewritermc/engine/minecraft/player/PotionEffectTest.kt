package com.typewritermc.engine.minecraft.player

import com.typewritermc.engine.minecraft.key.PotionEffectType
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds

val PotionEffectTest by testSuite {
    val speed = PotionEffectType.of("speed")

    test("an effect Minecraft can store has no problem, also without an end") {
        PotionEffect(speed, level = 1).problem() shouldBe null
        PotionEffect(speed, duration = null, level = 256).problem() shouldBe null
    }

    test("an effect no player can have says what is wrong with it") {
        for (level in listOf(-1, 0, 257)) {
            PotionEffect(speed, level = level).problem() shouldBe "A potion effect has level 1 to 256, not $level."
        }
        for (duration in listOf(Duration.ZERO, (-1).seconds)) {
            PotionEffect(speed, duration = duration).problem() shouldBe "A potion effect lasts some time, not $duration."
        }
    }

    test("a server has a name") {
        shouldThrow<IllegalArgumentException> { ServerName(" ") }
    }
}
