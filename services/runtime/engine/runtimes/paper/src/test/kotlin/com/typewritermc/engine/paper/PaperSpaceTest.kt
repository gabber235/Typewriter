package com.typewritermc.engine.paper

import com.typewritermc.engine.minecraft.player.ActionResult
import com.typewritermc.engine.minecraft.space.BlockFormulas.block
import com.typewritermc.engine.minecraft.space.BlockFormulas.offset
import com.typewritermc.engine.minecraft.space.BlockVec
import com.typewritermc.engine.minecraft.space.Direction
import com.typewritermc.engine.minecraft.space.FacingFormulas.forward
import com.typewritermc.engine.minecraft.space.FacingFormulas.rotation
import com.typewritermc.engine.minecraft.space.Location
import com.typewritermc.engine.minecraft.space.Position
import com.typewritermc.engine.minecraft.space.Quaternion
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.axisRotation
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.quaternion
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.rotate
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.times
import com.typewritermc.engine.minecraft.space.Rotation
import com.typewritermc.engine.minecraft.space.TransformFormulas.rotationTransform
import com.typewritermc.engine.minecraft.space.TransformFormulas.scaleTransform
import com.typewritermc.engine.minecraft.space.TransformFormulas.times
import com.typewritermc.engine.minecraft.space.TransformFormulas.transformPoint
import com.typewritermc.engine.minecraft.space.TransformFormulas.translationTransform
import com.typewritermc.engine.minecraft.space.Vec3
import com.typewritermc.engine.minecraft.space.World
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.withClue
import io.kotest.matchers.doubles.plusOrMinus
import io.kotest.matchers.shouldBe
import org.bukkit.block.BlockFace
import org.bukkit.util.Vector
import org.joml.Matrix4d
import org.joml.Quaterniond
import org.joml.Vector3d
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds
import org.bukkit.Location as BukkitLocation

/** Yaw and pitch are stored as Float, so what is computed from them is this close to the exact answer. */
private const val CLOSE = 1e-4

private val YAWS = listOf(-180.0, -135.0, -90.0, -30.0, 0.0, 45.0, 90.0, 170.0)
private val PITCHES = listOf(-89.0, -45.0, 0.0, 30.0, 89.0)

private infix fun Vec3?.shouldBeNear(expected: Vec3) {
    val actual = checkNotNull(this)
    withClue("$actual should be near $expected") {
        actual.x shouldBe (expected.x plusOrMinus CLOSE)
        actual.y shouldBe (expected.y plusOrMinus CLOSE)
        actual.z shouldBe (expected.z plusOrMinus CLOSE)
    }
}

private fun Vector3d.toVec3() = Vec3(x, y, z)

private fun Quaternion.toJoml() = Quaterniond(x, y, z, w)

// The spatial functions never see Paper, so these hold them to Paper's own math: Bukkit's for facings and blocks, and
// JOML's, which Minecraft and its display entities use, for quaternions and matrices.
val PaperSpaceTest by testSuite {
    test("a facing looks where Paper says it does, and a direction faces back the same way") {
        for (yaw in YAWS) {
            for (pitch in PITCHES) {
                val paper = BukkitLocation(null, 0.0, 0.0, 0.0, yaw.toFloat(), pitch.toFloat())
                val facing = Rotation(yaw.toFloat(), pitch.toFloat())
                val direction = paper.direction.vec3

                facing.forward shouldBeNear direction

                val back = BukkitLocation(null, 0.0, 0.0, 0.0).setDirection(paper.direction)
                val rotation = checkNotNull(direction.rotation)
                withClue(facing) {
                    BukkitLocation.normalizeYaw(rotation.yaw - back.yaw).toDouble() shouldBe (0.0 plusOrMinus CLOSE)
                    rotation.pitch.toDouble() shouldBe (back.pitch.toDouble() plusOrMinus CLOSE)
                }
            }
        }
    }

    test("each side of a block is one block out along the axis Paper gives it") {
        Direction.entries.associateWith { it.offset } shouldBe
            listOf(BlockFace.DOWN, BlockFace.UP, BlockFace.NORTH, BlockFace.SOUTH, BlockFace.WEST, BlockFace.EAST).associate {
                checkNotNull(it.side) to BlockVec(it.modX, it.modY, it.modZ)
            }
        BlockFace.NORTH_EAST.side shouldBe null
    }

    test("a point lies in the block Paper puts it in, also below zero") {
        for (coordinate in listOf(-2.0, -1.5, -0.001, 0.0, 0.999, 7.0)) {
            val paper = BukkitLocation(null, coordinate, coordinate, coordinate)
            Vec3(coordinate, coordinate, coordinate).block shouldBe BlockVec(paper.blockX, paper.blockY, paper.blockZ)
        }
    }

    test("a view as a quaternion turns every axis as Minecraft turns a head") {
        for (yaw in YAWS) {
            for (pitch in PITCHES) {
                val game = Quaterniond().rotationYXZ(-Math.toRadians(yaw), Math.toRadians(pitch), 0.0)
                for (axis in listOf(Vec3(1.0, 0.0, 0.0), Vec3(0.0, 1.0, 0.0), Vec3(0.0, 0.0, 1.0))) {
                    axis.rotate(quaternion(yaw, pitch)) shouldBeNear game.transform(Vector3d(axis.x, axis.y, axis.z)).toVec3()
                }
            }
        }
    }

    test("a turn around an axis goes the way Paper turns a vector") {
        val axis = Vec3(1.0, 2.0, -3.0)
        val point = Vec3(4.0, -1.0, 2.0)
        for (angle in listOf(-120.0, 30.0, 90.0)) {
            val paper = point.bukkit.rotateAroundAxis(Vector(axis.x, axis.y, axis.z), Math.toRadians(angle))
            point.rotate(checkNotNull(axisRotation(axis, angle))) shouldBeNear paper.vec3
        }
    }

    test("products of quaternions and of matrices apply their right side first, as JOML's do") {
        val turn = checkNotNull(axisRotation(Vec3(0.0, 1.0, 0.0), 90.0))
        val tilt = checkNotNull(axisRotation(Vec3(1.0, 0.0, 0.0), 30.0))
        val point = Vec3(1.0, 2.0, 3.0)

        val combined = turn.toJoml().mul(tilt.toJoml())
        point.rotate(turn * tilt) shouldBeNear combined.transform(Vector3d(1.0, 2.0, 3.0)).toVec3()

        val ours = translationTransform(Vec3(5.0, 0.0, -2.0)) * rotationTransform(turn) * scaleTransform(Vec3(2.0, 1.0, 0.5))
        val joml = Matrix4d().translate(5.0, 0.0, -2.0).rotate(turn.toJoml()).scale(2.0, 1.0, 0.5)
        ours.transformPoint(point) shouldBeNear joml.transformPosition(Vector3d(1.0, 2.0, 3.0)).toVec3()
    }

    test("a Paper location reads as a position, with its yaw brought between -180 and 180") {
        val overworld = World("minecraft:overworld")

        BukkitLocation(null, 1.5, 64.0, -2.5, 270f, 10f).positionIn(overworld) shouldBe Position(overworld, 1.5, 64.0, -2.5, -90f, 10f)
    }

    test("a push adds to how something moves, unless the sum is too large for a number") {
        val moving = Vector(0.0, 0.5, 0.0)

        moving.pushed(Vec3(1.0, 0.25, -2.0)) shouldBe Vector(1.0, 0.75, -2.0)
        Vector(Double.MAX_VALUE, 0.0, 0.0).pushed(Vec3(Double.MAX_VALUE, 0.0, 0.0)) shouldBe null
        moving shouldBe Vector(0.0, 0.5, 0.0)
    }

    test("a place is refused below its world and beyond where the game lets anybody stand, and not above the highest block") {
        val overworld = World("minecraft:overworld")

        fun refusal(
            x: Double = 0.0,
            y: Double = 64.0,
            z: Double = 0.0,
        ) = Location(overworld, x, y, z).outside(minHeight = -64)

        listOf(refusal(), refusal(y = -64.0), refusal(y = 5_000.0), refusal(x = 29_999_999.0)) shouldBe listOf(null, null, null, null)
        refusal(y = -64.1) shouldBe "That place is below the world."
        refusal(y = 1e9) shouldBe "That place is too high."
        for (beyond in listOf(30_000_000.0, -1e300)) {
            refusal(x = beyond) shouldBe "That place is beyond the edge of the world."
            refusal(z = beyond) shouldBe "That place is beyond the edge of the world."
        }
    }

    test("a player who left is what an action came to, whatever Paper said of it") {
        val stopped = "Something stopped it."

        outcome(connected = true, went = true, stopped) shouldBe ActionResult.Done
        outcome(connected = true, went = false, stopped) shouldBe ActionResult.Refused(stopped)
        outcome(connected = false, went = true, stopped) shouldBe GONE
        outcome(connected = false, went = false, stopped) shouldBe GONE
    }

    test("a fire lasts its whole duration, a started tick included, and never less than none") {
        val ticks = listOf(2.seconds, 75.milliseconds, Duration.ZERO, Duration.INFINITE, (-1).seconds).map { it.fireTicks }

        ticks shouldBe listOf(40, 2, 0, Int.MAX_VALUE, null)
    }
}
