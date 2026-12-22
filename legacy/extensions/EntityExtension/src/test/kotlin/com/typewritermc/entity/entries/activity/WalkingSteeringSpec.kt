package com.typewritermc.entity.entries.activity

import com.typewritermc.core.utils.point.Vector
import com.typewritermc.core.utils.point.World
import com.typewritermc.engine.paper.entry.entity.PositionProperty
import io.kotest.core.spec.style.FunSpec
import io.kotest.matchers.booleans.shouldBeFalse
import io.kotest.matchers.booleans.shouldBeTrue
import io.kotest.matchers.floats.plusOrMinus
import io.kotest.matchers.shouldBe

class WalkingSteeringSpec : FunSpec({
    val world = World("walking-world")

    fun positionAt(x: Double, y: Double, z: Double, yaw: Float = 0f, pitch: Float = 0f) =
        PositionProperty(world, x, y, z, yaw, pitch)

    context("walkingLookRotation") {
        test("a target ahead on flat ground keeps the head level") {
            val location = positionAt(0.5, 65.0, 0.5)
            val (_, pitch) = walkingLookRotation(location, Vector(3.5, 65.0, 0.5), Velocity(0f), Velocity(0f))

            pitch shouldBe (0f plusOrMinus 1f)
        }

        test("a target ahead turns the yaw towards it") {
            val location = positionAt(0.5, 65.0, 0.5, yaw = 0f)
            var yaw = location.yaw
            val yawVelocity = Velocity(0f)
            repeat(40) {
                yaw = walkingLookRotation(
                    positionAt(0.5, 65.0, 0.5, yaw = yaw),
                    Vector(3.5, 65.0, 0.5),
                    yawVelocity,
                    Velocity(0f),
                ).first
            }

            yaw shouldBe (-90f plusOrMinus 2f)
        }

        test("a node underneath the entity does not pitch the head down") {
            val location = positionAt(0.5, 65.0, 0.5)
            val (_, pitch) = walkingLookRotation(location, Vector(0.6, 64.0, 0.5), Velocity(0f), Velocity(0f))

            pitch shouldBe (0f plusOrMinus 1f)
        }

        test("a head already pitched down levels back out over a node underneath") {
            var pitch = 60f
            val pitchVelocity = Velocity(0f)
            repeat(40) {
                pitch = walkingLookRotation(
                    positionAt(0.5, 65.0, 0.5, pitch = pitch),
                    Vector(0.6, 64.0, 0.5),
                    Velocity(0f),
                    pitchVelocity,
                ).second
            }

            pitch shouldBe (0f plusOrMinus 2f)
        }

        test("a node underneath keeps the current yaw instead of spinning") {
            val location = positionAt(0.5, 65.0, 0.5, yaw = 42f)
            val (yaw, _) = walkingLookRotation(location, Vector(0.6, 64.0, 0.5), Velocity(0f), Velocity(0f))

            yaw shouldBe 42f
        }

        test("descending terrain still pitches the head down towards the slope") {
            val location = positionAt(0.5, 65.0, 0.5)
            var pitch = location.pitch
            val pitchVelocity = Velocity(0f)
            repeat(40) {
                pitch = walkingLookRotation(
                    positionAt(0.5, 65.0, 0.5, pitch = pitch),
                    Vector(3.5, 62.0, 0.5),
                    Velocity(0f),
                    pitchVelocity,
                ).second
            }

            pitch shouldBe (45f plusOrMinus 2f)
        }
    }

    context("canAdvancePastNode") {
        val onNodeRadiusSquared = 0.001
        val arrivalRadiusSquared = 0.15 * 0.15
        val passRadiusSquared = 1.0
        val maxStepHeight = 0.6

        fun advance(
            location: PositionProperty,
            node: PositionProperty,
            requiresArrival: Boolean = false,
            isShortcutClear: Boolean = true,
        ) = canAdvancePastNode(
            location,
            node,
            requiresArrival,
            maxStepHeight,
            onNodeRadiusSquared,
            arrivalRadiusSquared,
            passRadiusSquared,
        ) { isShortcutClear }

        test("standing on a node always advances") {
            val location = positionAt(1.0, 65.0, 0.5)
            val node = positionAt(1.01, 65.0, 0.5)

            advance(location, node, isShortcutClear = false).shouldBeTrue()
            advance(location, node, requiresArrival = true, isShortcutClear = false).shouldBeTrue()
        }

        test("an intermediate node on the same level can be passed early") {
            val location = positionAt(0.5, 65.0, 0.5)
            val node = positionAt(1.4, 65.0, 0.5)

            advance(location, node).shouldBeTrue()
        }

        test("a node requiring arrival cannot be passed early") {
            val location = positionAt(0.5, 65.0, 0.5)
            val node = positionAt(1.4, 65.0, 0.5)

            advance(location, node, requiresArrival = true).shouldBeFalse()
        }

        test("a node requiring arrival is passed from within the arrival radius") {
            val location = positionAt(1.0, 65.0, 0.5)
            val node = positionAt(1.1, 65.0, 0.5)

            advance(location, node, requiresArrival = true).shouldBeTrue()
        }

        test("a node is not passed while the way to the next node is blocked") {
            val nearby = positionAt(0.5, 65.0, 0.5)
            val arrived = positionAt(1.3, 65.0, 0.5)
            val node = positionAt(1.4, 65.0, 0.5)

            advance(nearby, node, isShortcutClear = false).shouldBeFalse()
            advance(arrived, node, isShortcutClear = false).shouldBeFalse()
            advance(arrived, node, requiresArrival = true, isShortcutClear = false).shouldBeFalse()
        }

        test("a node above step height cannot be cut short") {
            val location = positionAt(0.5, 65.0, 0.5)
            val node = positionAt(1.4, 66.0, 0.5)

            advance(location, node).shouldBeFalse()
        }

        test("standing on a node ignores a height difference within step height") {
            val location = positionAt(1.0, 65.5, 0.5)
            val node = positionAt(1.0, 65.0, 0.5)

            advance(location, node, requiresArrival = true, isShortcutClear = false).shouldBeTrue()
        }

        test("standing on a node requires the entity to be within step height of it") {
            val location = positionAt(1.0, 65.0, 0.5)
            val node = positionAt(1.0, 66.0, 0.5)

            advance(location, node, requiresArrival = true).shouldBeFalse()
        }

        test("a node too far away does not advance") {
            val location = positionAt(0.5, 65.0, 0.5)
            val node = positionAt(2.0, 65.0, 0.5)

            advance(location, node).shouldBeFalse()
        }
    }

    context("slideAlongBlockedAxis") {
        val speed = 0.2

        fun slide(dx: Double, dz: Double, blockedOnX: Boolean = false, blockedOnZ: Boolean = false) =
            slideAlongBlockedAxis(0.02, 0.19, dx, dz, speed, blockedOnX, blockedOnZ)

        test("an unblocked move keeps its velocity") {
            slide(dx = 0.1, dz = 1.0) shouldBe (0.02 to 0.19)
        }

        test("a move blocked on one axis covers the offset on the other axis") {
            slide(dx = 0.1, dz = 1.0, blockedOnZ = true) shouldBe (0.1 to 0.19)
            slide(dx = 0.1, dz = -0.15, blockedOnX = true) shouldBe (0.02 to -0.15)
        }

        test("the slide does not exceed the walking speed") {
            slide(dx = -0.7, dz = 1.0, blockedOnZ = true) shouldBe (-speed to 0.19)
        }

        test("a move blocked on both axes keeps its velocity") {
            slide(dx = 0.1, dz = 1.0, blockedOnX = true, blockedOnZ = true) shouldBe (0.02 to 0.19)
        }
    }
})
