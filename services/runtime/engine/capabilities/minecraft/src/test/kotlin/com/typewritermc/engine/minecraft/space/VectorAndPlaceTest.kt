package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.PlaceFormulas.distance
import com.typewritermc.engine.minecraft.space.PlaceFormulas.furthest
import com.typewritermc.engine.minecraft.space.PlaceFormulas.inWorld
import com.typewritermc.engine.minecraft.space.PlaceFormulas.isInRange
import com.typewritermc.engine.minecraft.space.PlaceFormulas.lerp
import com.typewritermc.engine.minecraft.space.PlaceFormulas.location
import com.typewritermc.engine.minecraft.space.PlaceFormulas.minus
import com.typewritermc.engine.minecraft.space.PlaceFormulas.nearest
import com.typewritermc.engine.minecraft.space.PlaceFormulas.with
import com.typewritermc.engine.minecraft.space.PlaceFormulas.within
import com.typewritermc.engine.minecraft.space.VectorFormulas.add
import com.typewritermc.engine.minecraft.space.VectorFormulas.angle
import com.typewritermc.engine.minecraft.space.VectorFormulas.cross
import com.typewritermc.engine.minecraft.space.VectorFormulas.dot
import com.typewritermc.engine.minecraft.space.VectorFormulas.length
import com.typewritermc.engine.minecraft.space.VectorFormulas.normalize
import com.typewritermc.engine.minecraft.space.VectorFormulas.plus
import com.typewritermc.engine.minecraft.space.VectorFormulas.project
import com.typewritermc.engine.minecraft.space.VectorFormulas.reflect
import com.typewritermc.engine.minecraft.space.VectorFormulas.times
import com.typewritermc.engine.minecraft.space.VectorFormulas.withY
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.doubles.plusOrMinus
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlin.random.Random

val VectorAndPlaceTest by testSuite {
    val spawn = Position(overworld, 10.0, 64.0, -5.0, 45f, 10f)

    test("moving a value keeps its type, world and facing") {
        val moved: Position = spawn.withY(70.0).add(z = 2.0) + Vec3(1.0, 0.0, 0.0)
        moved shouldBe Position(overworld, 11.0, 70.0, -3.0, 45f, 10f)
        val location: Location = spawn.location.add(x = 1.0)
        location shouldBe Location(overworld, 11.0, 64.0, -5.0)
    }

    test("a rotation turns a location into a position, and replaces the one a position has") {
        val facing = Rotation(90f, 0f)
        spawn.location.with(facing) shouldBe Position(overworld, 10.0, 64.0, -5.0, 90f, 0f)
        spawn.with(facing) shouldBe Position(overworld, 10.0, 64.0, -5.0, 90f, 0f)
    }

    test("two places compare within one world and have no answer across worlds") {
        val here = Location(overworld, 0.0, 0.0, 0.0)
        val near = Position(overworld, 3.0, 4.0, 0.0, 0f, 0f)
        val elsewhere = Location(arena, 3.0, 4.0, 0.0)

        here.distance(near) shouldBe 5.0
        near - here shouldBe Vec3(3.0, 4.0, 0.0)
        here.isInRange(near, 5.0) shouldBe true
        here.isInRange(near, 4.9) shouldBe false

        here.distance(elsewhere).shouldBeNull()
        (elsewhere - here).shouldBeNull()
        here.isInRange(elsewhere, 1_000.0) shouldBe false
        here.lerp(elsewhere, 0.5).shouldBeNull()
    }

    test("nearest, furthest and within pass over places in another world") {
        val here = Location(overworld, 0.0, 0.0, 0.0)
        val close = Location(overworld, 2.0, 0.0, 0.0)
        val far = Location(overworld, 9.0, 0.0, 0.0)
        val places = listOf(Location(arena, 0.0, 0.0, 0.0), far, close, Location(arena, 99.0, 0.0, 0.0))

        places.nearest(here) shouldBe close
        places.furthest(here) shouldBe far
        places.within(here, 5.0) shouldBe listOf(close)
        places.nearest(Location(World("myserver:empty"), 0.0, 0.0, 0.0)).shouldBeNull()
    }

    test("a vector gets its world when it is placed") {
        Vec3(1.0, 2.0, 3.0).inWorld(arena) shouldBe Location(arena, 1.0, 2.0, 3.0)
        Pose(1.0, 2.0, 3.0, 4f, 5f).inWorld(arena) shouldBe Position(arena, 1.0, 2.0, 3.0, 4f, 5f)
    }

    test("the cross product is right handed") {
        Vec3(1.0, 0.0, 0.0).cross(Vec3(0.0, 1.0, 0.0)) shouldBe Vec3(0.0, 0.0, 1.0)
    }

    test("projection, reflection and angle ignore how long the other vector is") {
        Vec3(3.0, 4.0, 0.0).project(Vec3(10.0, 0.0, 0.0)) shouldBeNear Vec3(3.0, 0.0, 0.0)
        Vec3(3.0, -4.0, 0.0).reflect(Vec3(0.0, 7.0, 0.0)) shouldBeNear Vec3(3.0, 4.0, 0.0)
        Vec3(5.0, 0.0, 0.0).angle(Vec3(0.0, 0.0, 2.0)) shouldBe 90.0
    }

    test("a vector without a direction has no answer") {
        val zero = Vec3(0.0, 0.0, 0.0)
        val one = Vec3(1.0, 0.0, 0.0)
        zero.normalize().shouldBeNull()
        one.angle(zero).shouldBeNull()
        one.project(zero).shouldBeNull()
        one.reflect(zero).shouldBeNull()
    }

    test("very short and very long vectors still normalize") {
        listOf(Double.MIN_VALUE, 1e-200, 1e200, Double.MAX_VALUE).forEach { size ->
            Vec3(size, size, 0.0).normalize() shouldBeNear Vec3(0.70710678, 0.70710678, 0.0)
        }
    }

    test("a projection and what is left of the vector are at a right angle") {
        val random = Random(10)
        repeat(200) {
            val vector = random.vec3()
            val onto = random.vec3()
            val projected = vector.project(onto)!!
            (vector.dot(onto) - projected.dot(onto)) shouldBe (0.0 plusOrMinus 1e-8)
            vector.reflect(onto)!!.length shouldBe (vector.length plusOrMinus 1e-9)
        }
    }

    test("a result that is not finite fails, and no value can hold one") {
        shouldThrow<FormulaFailureException> { Vec3(Double.MAX_VALUE, 0.0, 0.0) * 2.0 }.reason shouldBe FormulaFailure.NotFinite
        shouldThrow<IllegalArgumentException> { Location(overworld, Double.NaN, 0.0, 0.0) }.message shouldBe "A coordinate must be finite."
        shouldThrow<IllegalArgumentException> { Rotation(Float.POSITIVE_INFINITY, 0f) }.message shouldBe "Yaw and pitch must be finite."
    }
}
