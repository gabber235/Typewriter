package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.CurveFormulas.alongPositions
import com.typewritermc.engine.minecraft.space.CurveFormulas.alongVectors
import com.typewritermc.engine.minecraft.space.CurveFormulas.bezier
import com.typewritermc.engine.minecraft.space.FacingFormulas.directionToWorld
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.axisRotation
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.inverse
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.quaternion
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.roll
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.rotate
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.rotateAround
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.rotation
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.slerp
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.times
import com.typewritermc.engine.minecraft.space.TransformFormulas.around
import com.typewritermc.engine.minecraft.space.TransformFormulas.identityTransform
import com.typewritermc.engine.minecraft.space.TransformFormulas.inverse
import com.typewritermc.engine.minecraft.space.TransformFormulas.rotationTransform
import com.typewritermc.engine.minecraft.space.TransformFormulas.scaleTransform
import com.typewritermc.engine.minecraft.space.TransformFormulas.then
import com.typewritermc.engine.minecraft.space.TransformFormulas.times
import com.typewritermc.engine.minecraft.space.TransformFormulas.transformDirection
import com.typewritermc.engine.minecraft.space.TransformFormulas.transformPoint
import com.typewritermc.engine.minecraft.space.TransformFormulas.transformedBy
import com.typewritermc.engine.minecraft.space.TransformFormulas.translationTransform
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.doubles.plusOrMinus
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.nulls.shouldNotBeNull
import io.kotest.matchers.shouldBe
import kotlin.random.Random

val TransformTest by testSuite {
    val x = Vec3(1.0, 0.0, 0.0)
    val y = Vec3(0.0, 1.0, 0.0)
    val z = Vec3(0.0, 0.0, 1.0)

    test("a rotation around an axis is right handed") {
        x.rotate(axisRotation(y, 90.0)!!) shouldBeNear Vec3(0.0, 0.0, -1.0)
        y.rotate(axisRotation(Vec3(5.0, 0.0, 0.0), 90.0)!!) shouldBeNear z
        axisRotation(Vec3(0.0, 0.0, 0.0), 90.0).shouldBeNull()
    }

    test("a facing's quaternion turns the way the facing does, and gives the facing back") {
        val random = Random(20)
        repeat(200) {
            val facing = random.rotation()
            val local = random.vec3()
            local.rotate(facing.quaternion) shouldBeNear facing.directionToWorld(local)
            val back = facing.quaternion.rotation
            back.yaw.toDouble() shouldBe (facing.yaw.toDouble() plusOrMinus 1e-3)
            back.pitch.toDouble() shouldBe (facing.pitch.toDouble() plusOrMinus 1e-3)
        }
    }

    test("yaw, pitch and roll describe the whole orientation, straight down too") {
        val random = Random(21)
        listOf(90.0, -90.0, 0.0, 35.0).forEach { pitch ->
            val original = quaternion(random.nextDouble(-180.0, 180.0), pitch, 40.0)
            val rebuilt = quaternion(original.rotation.yaw.toDouble(), original.rotation.pitch.toDouble(), original.roll)
            listOf(x, y, z).forEach { axis -> axis.rotate(rebuilt) shouldBeNear axis.rotate(original) }
        }
        quaternion(30.0, 20.0, 40.0).roll shouldBe (40.0 plusOrMinus 1e-3)
    }

    test("a product applies its right side first, for quaternions and transforms alike") {
        val turn = axisRotation(y, 90.0)!!
        val tilt = axisRotation(x, 90.0)!!
        z.rotate(turn * tilt) shouldBeNear z.rotate(tilt).rotate(turn)

        val moveThenTurn = rotationTransform(turn) * translationTransform(x)
        moveThenTurn.transformPoint(Vec3(0.0, 0.0, 0.0)) shouldBeNear Vec3(0.0, 0.0, -1.0)
        translationTransform(x).then(rotationTransform(turn)) shouldBe moveThenTurn
    }

    test("a slerp takes the short way whichever sign the quaternion has") {
        val from = axisRotation(y, 10.0)!!
        val to = axisRotation(y, 50.0)!!
        val negated = Quaternion(-to.x, -to.y, -to.z, -to.w)
        val halfway = z.rotate(axisRotation(y, 30.0)!!)
        z.rotate(from.slerp(to, 0.5)) shouldBeNear halfway
        z.rotate(from.slerp(negated, 0.5)) shouldBeNear halfway
        z.rotate(from.slerp(from, 0.5)) shouldBeNear z.rotate(from)
    }

    test("an inverse undoes a rotation, and a quaternion of nothing cannot exist") {
        val turn = quaternion(30.0, 20.0, 10.0)
        x.rotate(turn).rotate(turn.inverse) shouldBeNear x
        shouldThrow<IllegalArgumentException> { Quaternion(0.0, 0.0, 0.0, 0.0) }.message shouldBe "A quaternion cannot be all zeros."
    }

    test("turning around a pivot moves the point and keeps its world and facing") {
        val camera = Position(overworld, 12.0, 64.0, 0.0, 30f, 0f)
        val turned = camera.rotateAround(Vec3(10.0, 0.0, 0.0), axisRotation(y, 180.0)!!)
        turned.x shouldBe (8.0 plusOrMinus 1e-9)
        turned.copy(x = 0.0, z = 0.0) shouldBe Position(overworld, 0.0, 64.0, 0.0, 30f, 0f)
    }

    test("a direction ignores the translation that a point follows") {
        val transform = translationTransform(Vec3(5.0, 0.0, 0.0)) * scaleTransform(Vec3(2.0, 2.0, 2.0))
        transform.transformPoint(x) shouldBe Vec3(7.0, 0.0, 0.0)
        transform.transformDirection(x) shouldBe Vec3(2.0, 0.0, 0.0)
    }

    test("a transform around a pivot leaves the pivot where it is") {
        val pivot = Vec3(4.0, 5.0, 6.0)
        val grown = scaleTransform(Vec3(3.0, 3.0, 3.0)).around(pivot)
        grown.transformPoint(pivot) shouldBeNear pivot
        Location(arena, 5.0, 5.0, 6.0).transformedBy(grown) shouldBe Location(arena, 7.0, 5.0, 6.0)
    }

    test("an inverse brings every point back, however small the scale") {
        val random = Random(22)
        repeat(100) {
            val scale = Vec3(random.nextDouble(0.1, 5.0), random.nextDouble(-5.0, -0.1), random.nextDouble(0.1, 5.0))
            val turned = rotationTransform(random.rotation().quaternion) * scaleTransform(scale)
            val transform = translationTransform(random.vec3()) * turned
            val point = random.vec3()
            transform.inverse.shouldNotBeNull().transformPoint(transform.transformPoint(point)) shouldBeNear point
        }
        val tiny = scaleTransform(Vec3(1e-8, 1e-8, 1e-8))
        tiny.inverse.shouldNotBeNull().transformPoint(Vec3(1e-8, 0.0, 0.0)) shouldBeNear x
        identityTransform().inverse shouldBe identityTransform()
    }

    test("a transform that flattens space has no inverse") {
        scaleTransform(Vec3(1.0, 0.0, 1.0)).inverse.shouldBeNull()
        Transform(xAxis = x, yAxis = x, zAxis = z, translation = y).inverse.shouldBeNull()
    }

    test("a curve starts and ends at its outer points and passes through the others") {
        val points = listOf(Vec3(0.0, 0.0, 0.0), Vec3(10.0, 5.0, 0.0), Vec3(20.0, 0.0, 0.0))
        points.alongVectors(0.0) shouldBeNear points[0]
        points.alongVectors(0.5) shouldBeNear points[1]
        points.alongVectors(1.0) shouldBeNear points[2]
        points.alongVectors(7.0) shouldBeNear points[2]
        listOf(x).alongVectors(0.5) shouldBeNear x
        emptyList<Vec3>().alongVectors(0.5).shouldBeNull()
    }

    test("a camera path turns the short way, and a path over two worlds is none") {
        val start = Position(overworld, 0.0, 0.0, 0.0, 170f, 0f)
        val end = Position(overworld, 10.0, 0.0, 0.0, -170f, 0f)
        listOf(start, end).alongPositions(0.5) shouldBe Position(overworld, 5.0, 0.0, 0.0, -180f, 0f)
        listOf(start, end.copy(world = arena)).alongPositions(0.5).shouldBeNull()
    }

    test("a bezier curve is pulled toward its middle points") {
        val points = listOf(Vec3(0.0, 0.0, 0.0), Vec3(5.0, 10.0, 0.0), Vec3(10.0, 0.0, 0.0))
        points.bezier(0.0) shouldBeNear points[0]
        points.bezier(0.5) shouldBeNear Vec3(5.0, 5.0, 0.0)
        points.bezier(1.0) shouldBeNear points[2]
        emptyList<Vec3>().bezier(0.5).shouldBeNull()
    }
}
