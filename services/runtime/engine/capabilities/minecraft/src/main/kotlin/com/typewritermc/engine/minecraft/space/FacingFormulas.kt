package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.PlaceFormulas.inWorld
import com.typewritermc.engine.minecraft.space.PlaceFormulas.lerp
import com.typewritermc.engine.minecraft.space.PlaceFormulas.minus
import com.typewritermc.engine.minecraft.space.PlaceFormulas.vector
import com.typewritermc.engine.minecraft.space.PlaceFormulas.with
import com.typewritermc.engine.minecraft.space.VectorFormulas.dot
import com.typewritermc.engine.minecraft.space.VectorFormulas.minus
import com.typewritermc.engine.minecraft.space.VectorFormulas.plus
import com.typewritermc.engine.minecraft.space.VectorFormulas.times
import com.typewritermc.formula.TypewriterFormulaProvider
import kotlin.math.atan2
import kotlin.math.hypot

/**
 * Looking and moving by a facing. Angles are Minecraft's yaw and pitch in degrees. Local coordinates run left, up and
 * forward as seen by whoever faces that way, the order of a command's `^ ^ ^`; for a level look to the south they are
 * the world's own axes.
 */
@TypewriterFormulaProvider
object FacingFormulas {
    val HasRotation.rotation: Rotation get() = Rotation(yaw, pitch)

    /** The facing of this direction, level to the south for straight up or down at yaw 0, or null for a zero vector. */
    val Vec3.rotation: Rotation? get() = towards(this, uprightYaw = 0f)

    /** A facing from computed angles; its yaw wraps around and its pitch stops at straight up and down. */
    fun rotation(
        yaw: Double,
        pitch: Double,
    ): Rotation = rotationOf(yaw, pitch)

    /** One block in the direction of the look. */
    val HasRotation.forward: Vec3
        get() {
            val level = cosDegrees(pitch.toDouble())
            return vec3(-sinDegrees(yaw.toDouble()) * level, -sinDegrees(pitch.toDouble()), cosDegrees(yaw.toDouble()) * level)
        }

    /** One block ahead over the ground, however far up or down the look goes. */
    val HasRotation.horizontalForward: Vec3 get() = vec3(-sinDegrees(yaw.toDouble()), 0.0, cosDegrees(yaw.toDouble()))

    /** One block to the right hand; always level. */
    val HasRotation.right: Vec3 get() = vec3(-cosDegrees(yaw.toDouble()), 0.0, -sinDegrees(yaw.toDouble()))

    /** One block toward the top of the head, which is straight up only for a level look. */
    val HasRotation.up: Vec3
        get() {
            val lean = sinDegrees(pitch.toDouble())
            return vec3(-sinDegrees(yaw.toDouble()) * lean, cosDegrees(pitch.toDouble()), cosDegrees(yaw.toDouble()) * lean)
        }

    /** The side of a block this looks at over the ground: north, south, west or east. */
    val HasRotation.horizontalDirection: Direction
        get() =
            when (Math.floorMod(Math.round(yaw / 90.0), 4L)) {
                0L -> Direction.South
                1L -> Direction.West
                2L -> Direction.North
                else -> Direction.East
            }

    /** This value turned to the right and down by a number of degrees; the pitch stops at straight up and down. */
    fun <T : HasRotation> T.turn(
        yaw: Double = 0.0,
        pitch: Double = 0.0,
    ): T = facing(rotationOf(this.yaw + yaw, this.pitch + pitch))

    fun <T : HasRotation> T.withYaw(yaw: Double): T = facing(rotationOf(yaw, pitch.toDouble()))

    fun <T : HasRotation> T.withPitch(pitch: Double): T = facing(rotationOf(yaw.toDouble(), pitch))

    /** This point facing [target], or null when it is that very point. */
    fun Vec3.lookAt(target: Vec3): Pose? = (target - this).rotation?.let { with(it) }

    /** This pose facing [target]. Straight up or down keeps the yaw, and a target right here keeps the whole facing. */
    fun Pose.lookAt(target: Vec3): Pose = turnedTowards(target - vector)

    /** This position facing [target]. Straight up or down keeps the yaw, and a target right here keeps the whole facing. */
    fun Position.lookAt(target: Vec3): Position = turnedTowards(target - vector)

    /** This place facing [target], or null when they are the same point or in different worlds. */
    fun Location.lookAt(target: WorldPoint): Position? = (target - this)?.rotation?.let { with(it) }

    /** This position facing [target], as for a vector, or null when it is in another world. */
    fun Position.lookAt(target: WorldPoint): Position? = (target - this)?.let { turnedTowards(it) }

    /** This pose a number of blocks ahead over the ground, however far up or down the look goes. */
    fun Pose.ahead(blocks: Double): Pose = this + horizontalForward * blocks

    /** This position a number of blocks ahead over the ground, however far up or down the look goes. */
    fun Position.ahead(blocks: Double): Position = this + horizontalForward * blocks

    /** This pose moved by its own axes, so forward follows the look up and down as well. */
    fun Pose.relative(
        forward: Double = 0.0,
        right: Double = 0.0,
        up: Double = 0.0,
    ): Pose = this + directionToWorld(vec3(-right, up, forward))

    /** This position moved by its own axes, so forward follows the look up and down as well. */
    fun Position.relative(
        forward: Double = 0.0,
        right: Double = 0.0,
        up: Double = 0.0,
    ): Position = this + directionToWorld(vec3(-right, up, forward))

    /** An offset in local coordinates (left, up, forward) as an offset in the world. */
    fun HasRotation.directionToWorld(local: Vec3): Vec3 = right * -local.x + up * local.y + forward * local.z

    /** An offset in the world as an offset in local coordinates (left, up, forward). */
    fun HasRotation.directionToLocal(offset: Vec3): Vec3 = vec3(-offset.dot(right), offset.dot(up), offset.dot(forward))

    /** The point that lies at these local coordinates (left, up, forward) as seen from here. */
    fun Pose.pointToWorld(local: Vec3): Vec3 = vector + directionToWorld(local)

    /** The place that lies at these local coordinates (left, up, forward) as seen from here. */
    fun Position.pointToWorld(local: Vec3): Location = (vector + directionToWorld(local)).inWorld(world)

    /** Where [point] lies as seen from here, in local coordinates (left, up, forward). */
    fun Pose.pointToLocal(point: Vec3): Vec3 = directionToLocal(point - vector)

    /** Where [point] lies as seen from here, in local coordinates (left, up, forward), or null across worlds. */
    fun Position.pointToLocal(point: WorldPoint): Vec3? = (point - this)?.let { directionToLocal(it) }

    /** The facing at [progress] on the short way round to [to]. */
    fun Rotation.lerp(
        to: Rotation,
        progress: Double,
    ): Rotation {
        val turn = wrapDegrees(to.yaw.toDouble() - yaw)
        return rotationOf(yaw + turn * progress, between(pitch.toDouble(), to.pitch.toDouble(), progress))
    }

    /** The pose at [progress] on the straight way to [to], turning the short way round. */
    fun Pose.lerp(
        to: Pose,
        progress: Double,
    ): Pose = vector.lerp(to.vector, progress).with(rotation.lerp(to.rotation, progress))

    /** The position at [progress] on the straight way to [to], turning the short way round, or null across worlds. */
    fun Position.lerp(
        to: Position,
        progress: Double,
    ): Position? =
        if (world == to.world) {
            vector.lerp(to.vector, progress).with(rotation.lerp(to.rotation, progress)).inWorld(world)
        } else {
            null
        }

    private fun <T : HasRotation> T.turnedTowards(direction: Vec3): T = towards(direction, uprightYaw = yaw)?.let { facing(it) } ?: this

    /** The facing of [direction], or null when it is zero. Straight up and down have no yaw of their own, so [uprightYaw] is used. */
    private fun towards(
        direction: Vec3,
        uprightYaw: Float,
    ): Rotation? {
        val (x, y, z) = direction
        if (x == 0.0 && y == 0.0 && z == 0.0) return null
        val level = hypot(x, z)
        val yaw = if (level == 0.0) uprightYaw.toDouble() else Math.toDegrees(atan2(-x, z))
        return rotationOf(yaw, -Math.toDegrees(atan2(y, level)))
    }
}
