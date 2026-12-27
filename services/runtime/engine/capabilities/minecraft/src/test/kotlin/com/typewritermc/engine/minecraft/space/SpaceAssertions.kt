package com.typewritermc.engine.minecraft.space

import io.kotest.assertions.withClue
import io.kotest.matchers.doubles.plusOrMinus
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import kotlin.random.Random

/** Yaw and pitch are stored as Float, so a point computed from them is this close to the exact one. */
private const val CLOSE = 1e-4

internal infix fun Vec3?.shouldBeNear(expected: Vec3) {
    val actual = this.shouldNotBeNull()
    withClue("$actual should be near $expected") {
        actual.x shouldBe (expected.x plusOrMinus CLOSE)
        actual.y shouldBe (expected.y plusOrMinus CLOSE)
        actual.z shouldBe (expected.z plusOrMinus CLOSE)
    }
}

internal fun Random.vec3(): Vec3 = Vec3(nextDouble(-100.0, 100.0), nextDouble(-100.0, 100.0), nextDouble(-100.0, 100.0))

internal fun Random.rotation(): Rotation = Rotation(nextDouble(-180.0, 180.0).toFloat(), nextDouble(-89.0, 89.0).toFloat())

internal val overworld = World("minecraft:overworld")
internal val arena = World("myserver:arena")
