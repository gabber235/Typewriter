package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.FacingFormulas.ahead
import com.typewritermc.engine.minecraft.space.FacingFormulas.directionToLocal
import com.typewritermc.engine.minecraft.space.FacingFormulas.directionToWorld
import com.typewritermc.engine.minecraft.space.FacingFormulas.forward
import com.typewritermc.engine.minecraft.space.FacingFormulas.horizontalDirection
import com.typewritermc.engine.minecraft.space.FacingFormulas.horizontalForward
import com.typewritermc.engine.minecraft.space.FacingFormulas.lerp
import com.typewritermc.engine.minecraft.space.FacingFormulas.lookAt
import com.typewritermc.engine.minecraft.space.FacingFormulas.pointToLocal
import com.typewritermc.engine.minecraft.space.FacingFormulas.pointToWorld
import com.typewritermc.engine.minecraft.space.FacingFormulas.relative
import com.typewritermc.engine.minecraft.space.FacingFormulas.right
import com.typewritermc.engine.minecraft.space.FacingFormulas.rotation
import com.typewritermc.engine.minecraft.space.FacingFormulas.turn
import com.typewritermc.engine.minecraft.space.FacingFormulas.up
import com.typewritermc.engine.minecraft.space.PlaceFormulas.vector
import com.typewritermc.engine.minecraft.space.VectorFormulas.normalize
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlin.random.Random

val FacingTest by testSuite {
    val south = Vec3(0.0, 0.0, 1.0)
    val west = Vec3(-1.0, 0.0, 0.0)
    val north = Vec3(0.0, 0.0, -1.0)
    val east = Vec3(1.0, 0.0, 0.0)
    val top = Vec3(0.0, 1.0, 0.0)

    test("yaw turns from south over west, and the right hand is a quarter turn further") {
        listOf(
            Triple(0f, south, west),
            Triple(90f, west, north),
            Triple(180f, north, east),
            Triple(-90f, east, south),
            Triple(270f, east, south),
        ).forEach { (yaw, forward, right) ->
            withClue(yaw) {
                // Exact, so a step along an axis never slips into the block next to it.
                Rotation(yaw, 0f).forward shouldBe forward
                Rotation(yaw, 0f).right shouldBe right
                Rotation(yaw, 0f).up shouldBe top
            }
        }
    }

    test("a positive pitch looks down, while the horizontal forward stays level") {
        val down = Rotation(0f, 90f)
        down.forward shouldBe Vec3(0.0, -1.0, 0.0)
        down.up shouldBe south
        down.horizontalForward shouldBe south
    }

    test("a guide stands level ahead of a player who looks at the ground") {
        val player = Position(overworld, 0.0, 64.0, 0.0, 180f, 60f)
        player.ahead(2.0) shouldBe Position(overworld, 0.0, 64.0, -2.0, 180f, 60f)
    }

    test("a relative step follows the facing, pitch included") {
        val player = Pose(0.0, 64.0, 0.0, 90f, 0f)
        player.relative(forward = 2.0, right = 1.0, up = 3.0) shouldBe Pose(-2.0, 67.0, -1.0, 90f, 0f)
        Pose(0.0, 64.0, 0.0, 0f, 90f).relative(forward = 2.0) shouldBe Pose(0.0, 62.0, 0.0, 0f, 90f)
    }

    test("looking at a point and walking that way reaches it") {
        val random = Random(11)
        repeat(200) {
            val from = random.vec3()
            val to = random.vec3()
            from.lookAt(to)!!.forward shouldBeNear Vec3(to.x - from.x, to.y - from.y, to.z - from.z).normalize()!!
        }
    }

    test("looking straight up or down keeps the yaw") {
        Pose(0.0, 0.0, 0.0, 30f, 0f).lookAt(Vec3(0.0, 5.0, 0.0)) shouldBe Pose(0.0, 0.0, 0.0, 30f, -90f)
    }

    test("a point that is already there leaves the facing alone, and gives a value without one no facing") {
        Pose(1.0, 2.0, 3.0, 30f, 10f).lookAt(Vec3(1.0, 2.0, 3.0)) shouldBe Pose(1.0, 2.0, 3.0, 30f, 10f)
        Vec3(1.0, 2.0, 3.0).lookAt(Vec3(1.0, 2.0, 3.0)).shouldBeNull()
        Vec3(0.0, 0.0, 0.0).rotation.shouldBeNull()
    }

    test("nobody looks at a place in another world") {
        val player = Position(overworld, 0.0, 0.0, 0.0, 0f, 0f)
        player.lookAt(Location(arena, 5.0, 0.0, 0.0)).shouldBeNull()
        player.lookAt(Location(overworld, 5.0, 0.0, 0.0)) shouldBe Position(overworld, 0.0, 0.0, 0.0, -90f, 0f)
    }

    test("turning wraps the yaw and stops the pitch at straight up and down") {
        Rotation(170f, 80f).turn(yaw = 20.0, pitch = 20.0) shouldBe Rotation(-170f, 90f)
        Rotation(-170f, -80f).turn(yaw = -20.0, pitch = -20.0) shouldBe Rotation(170f, -90f)
    }

    test("a turn between two facings takes the short way round") {
        Rotation(170f, 0f).lerp(Rotation(-170f, 20f), 0.25) shouldBe Rotation(175f, 5f)
        Rotation(-170f, 0f).lerp(Rotation(170f, 0f), 0.75) shouldBe Rotation(175f, 0f)
    }

    test("a camera point between two positions moves and turns, and cannot cross worlds") {
        val from = Position(overworld, 0.0, 0.0, 0.0, 170f, 0f)
        from.lerp(Position(overworld, 10.0, 20.0, 0.0, -170f, 10f), 0.5) shouldBe Position(overworld, 5.0, 10.0, 0.0, -180f, 5f)
        from.lerp(Position(arena, 10.0, 20.0, 0.0, 0f, 0f), 0.5).shouldBeNull()
    }

    test("the local axes are left, up and forward, as in a command's caret coordinates") {
        val facingWest = Rotation(90f, 0f)
        facingWest.directionToWorld(Vec3(1.0, 0.0, 0.0)) shouldBe south
        facingWest.directionToWorld(Vec3(0.0, 0.0, 1.0)) shouldBe west
        // Level south is the world's own frame.
        Rotation(0f, 0f).directionToWorld(Vec3(1.0, 2.0, 3.0)) shouldBe Vec3(1.0, 2.0, 3.0)
    }

    test("a point and a direction come back from local coordinates") {
        val random = Random(12)
        repeat(200) {
            val rotation = random.rotation()
            val at = random.vec3()
            val value = random.vec3()
            val pose = Pose(at.x, at.y, at.z, rotation.yaw, rotation.pitch)
            rotation.directionToLocal(rotation.directionToWorld(value)) shouldBeNear value
            pose.pointToLocal(pose.pointToWorld(value)) shouldBeNear value
        }
    }

    test("local coordinates of a position stay in its world") {
        val stage = Position(overworld, 10.0, 0.0, 0.0, 90f, 0f)
        stage.pointToWorld(Vec3(0.0, 0.0, 4.0)) shouldBe Location(overworld, 6.0, 0.0, 0.0)
        stage.pointToLocal(Location(overworld, 6.0, 0.0, 0.0)) shouldBeNear Vec3(0.0, 0.0, 4.0)
        stage.pointToLocal(Location(arena, 6.0, 0.0, 0.0)).shouldBeNull()
        stage.vector shouldBe Vec3(10.0, 0.0, 0.0)
    }

    test("a yaw faces the nearest of the four sides") {
        listOf(
            0f to Direction.South,
            44f to Direction.South,
            46f to Direction.West,
            180f to Direction.North,
            -90f to Direction.East,
            315f to Direction.South,
        ).forEach { (yaw, side) ->
            withClue(yaw) { Rotation(yaw, 80f).horizontalDirection shouldBe side }
        }
    }
}
