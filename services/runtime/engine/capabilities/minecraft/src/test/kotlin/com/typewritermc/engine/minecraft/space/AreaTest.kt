package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.AreaFormulas.blockBox
import com.typewritermc.engine.minecraft.space.AreaFormulas.box
import com.typewritermc.engine.minecraft.space.AreaFormulas.boxBetween
import com.typewritermc.engine.minecraft.space.AreaFormulas.closestPoint
import com.typewritermc.engine.minecraft.space.AreaFormulas.contains
import com.typewritermc.engine.minecraft.space.AreaFormulas.grow
import com.typewritermc.engine.minecraft.space.AreaFormulas.hit
import com.typewritermc.engine.minecraft.space.AreaFormulas.intersection
import com.typewritermc.engine.minecraft.space.AreaFormulas.overlaps
import com.typewritermc.engine.minecraft.space.AreaFormulas.ray
import com.typewritermc.engine.minecraft.space.AreaFormulas.volume
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe

val AreaTest by testSuite {
    val unit = Box(Vec3(0.0, 0.0, 0.0), Vec3(1.0, 1.0, 1.0))
    val east = Vec3(1.0, 0.0, 0.0)

    test("two corners make a box in any order, and a box cannot be inside out") {
        boxBetween(Vec3(1.0, 0.0, 1.0), Vec3(0.0, 1.0, 0.0)) shouldBe unit
        shouldThrow<IllegalArgumentException> { Box(Vec3(1.0, 0.0, 0.0), Vec3(0.0, 1.0, 1.0)) }.message shouldBe
            "A box needs its smallest corner first."
    }

    test("boxes that touch share no point, so a point is never in two of them") {
        val next = Box(Vec3(1.0, 0.0, 0.0), Vec3(2.0, 1.0, 1.0))
        val shared = Vec3(1.0, 0.5, 0.5)
        (shared in unit) shouldBe false
        (shared in next) shouldBe true
        unit.overlaps(next) shouldBe false
        unit.intersection(next).shouldBeNull()
        unit.intersection(Box(Vec3(0.5, 0.0, 0.0), Vec3(2.0, 1.0, 1.0))) shouldBe Box(Vec3(0.5, 0.0, 0.0), Vec3(1.0, 1.0, 1.0))
    }

    test("a box over two blocks covers both of them whole") {
        blockBox(BlockVec(1, 0, 0), BlockVec(-1, 0, 0)) shouldBe Box(Vec3(-1.0, 0.0, 0.0), Vec3(2.0, 1.0, 1.0))
        BlockLocation(overworld, -1, 2, 3).box.volume shouldBe 1.0
    }

    test("a box grows on every side, and cannot shrink past nothing") {
        unit.grow(1.0) shouldBe Box(Vec3(-1.0, -1.0, -1.0), Vec3(2.0, 2.0, 2.0))
        shouldThrow<IllegalArgumentException> { unit.grow(-0.6) }
    }

    test("a sphere holds its surface, and meets a box at the nearest point") {
        val sphere = Sphere(Vec3(3.0, 0.5, 0.5), 2.0)
        (Vec3(1.0, 0.5, 0.5) in sphere) shouldBe true
        (Vec3(0.9, 0.5, 0.5) in sphere) shouldBe false
        unit.closestPoint(sphere.center) shouldBe Vec3(1.0, 0.5, 0.5)
        sphere.overlaps(unit) shouldBe true
        Sphere(sphere.center, 1.9).overlaps(unit) shouldBe false
        // Both are 1.5 from a corner along each axis, which is further than 2 away.
        Sphere(Vec3(2.5, 2.5, 0.5), 2.0).overlaps(unit) shouldBe false
        shouldThrow<IllegalArgumentException> { Sphere(sphere.center, -1.0) }.message shouldBe "A sphere needs a radius of zero or more."
    }

    test("a ray meets the side of a box it reaches first, measured in blocks whatever its length") {
        Ray(Vec3(-2.0, 0.5, 0.5), Vec3(10.0, 0.0, 0.0)).hit(unit) shouldBe RayHit(Vec3(0.0, 0.5, 0.5), 2.0, Vec3(-1.0, 0.0, 0.0))
    }

    test("a ray misses a box beside it or behind it") {
        Ray(Vec3(-2.0, 1.5, 0.5), east).hit(unit).shouldBeNull()
        Ray(Vec3(2.0, 0.5, 0.5), east).hit(unit).shouldBeNull()
        Ray(Vec3(-2.0, -2.0, 0.5), Vec3(1.0, 5.0, 0.0)).hit(unit).shouldBeNull()
    }

    test("a ray that starts inside is there already, without a side it came through") {
        val inside = Vec3(0.5, 0.5, 0.5)
        Ray(inside, east).hit(unit) shouldBe RayHit(inside, 0.0, null)
        Ray(inside, east).hit(Sphere(inside, 1.0)) shouldBe RayHit(inside, 0.0, null)
    }

    test("a ray meets the near side of a sphere, or nothing") {
        val sphere = Sphere(Vec3(5.0, 0.0, 0.0), 2.0)
        val start = Vec3(0.0, 0.0, 0.0)
        Ray(start, east).hit(sphere) shouldBe RayHit(Vec3(3.0, 0.0, 0.0), 3.0, Vec3(-1.0, 0.0, 0.0))
        Ray(start, Vec3(-1.0, 0.0, 0.0)).hit(sphere).shouldBeNull()
        Ray(start, Vec3(0.0, 1.0, 0.0)).hit(sphere).shouldBeNull()
    }

    test("a position looks along its ray, and a ray needs a direction") {
        Position(overworld, 1.0, 2.0, 3.0, -90f, 0f).ray shouldBe Ray(Vec3(1.0, 2.0, 3.0), east)
        shouldThrow<IllegalArgumentException> { Ray(east, Vec3(0.0, 0.0, 0.0)) }.message shouldBe "A ray needs a direction."
    }
}
