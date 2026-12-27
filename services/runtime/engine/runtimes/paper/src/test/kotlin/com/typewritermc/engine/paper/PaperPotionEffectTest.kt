package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.key.PotionEffectType
import com.typewritermc.engine.minecraft.player.PotionEffect
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.matchers.shouldBe
import kotlin.time.Duration.Companion.days
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import org.bukkit.potion.PotionEffect as BukkitPotionEffect

val PaperPotionEffectTest by testSuite {
    val speed = PotionEffectType.of("speed")

    test("an effect lasts its whole duration in ticks, and one without an end never runs out") {
        val durations = listOf(2.seconds, 1.milliseconds, 10_000.days, null)

        durations.map { PotionEffect(speed, it).ticks } shouldBe listOf(40, 1, Int.MAX_VALUE, BukkitPotionEffect.INFINITE_DURATION)
    }

    test("only a look Minecraft would give an effect of the same strength counts as a change") {
        val plain = EffectLook(ambient = false, particles = true, icon = true)
        val beacon = plain.copy(ambient = true)

        plain.changesTo(plain) shouldBe false
        plain.changesTo(plain.copy(particles = false)) shouldBe true
        plain.changesTo(plain.copy(icon = false)) shouldBe true
        beacon.changesTo(plain) shouldBe true
        // Minecraft never makes an effect ambient that is not, so nothing was stopped when it stays as it is.
        plain.changesTo(beacon) shouldBe false
    }

    test("the first level is Paper's amplifier zero") {
        PotionEffect(speed, level = 1).amplifier shouldBe 0
        PotionEffect(speed, level = 256).amplifier shouldBe 255
    }
}
