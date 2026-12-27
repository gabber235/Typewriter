package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.FacingFormulas.directionToWorld
import com.typewritermc.engine.minecraft.space.FacingFormulas.rotation
import com.typewritermc.engine.minecraft.space.PlaceFormulas.vector
import com.typewritermc.engine.minecraft.space.VectorFormulas.cross
import com.typewritermc.engine.minecraft.space.VectorFormulas.dot
import com.typewritermc.engine.minecraft.space.VectorFormulas.minus
import com.typewritermc.engine.minecraft.space.VectorFormulas.normalize
import com.typewritermc.engine.minecraft.space.VectorFormulas.plus
import com.typewritermc.engine.minecraft.space.VectorFormulas.times
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.TypewriterType
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.sin

/**
 * A rotation in space, which unlike a [Rotation] can also roll and turn around any axis. Rotations are right handed.
 * Its length does not matter, only that it is not zero; every computed one has length 1.
 */
@TypewriterType(id = QUATERNION_TYPE_ID)
data class Quaternion(
    val x: Double,
    val y: Double,
    val z: Double,
    val w: Double,
) {
    init {
        require(x.isFinite() && y.isFinite() && z.isFinite() && w.isFinite()) { "A quaternion must be finite." }
        require(x != 0.0 || y != 0.0 || z != 0.0 || w != 0.0) { "A quaternion cannot be all zeros." }
    }
}

/** Building, combining and applying quaternions. In a product the right side applies first, as in Minecraft's own math. */
@TypewriterFormulaProvider
object QuaternionFormulas {
    /** The rotation that turns the south facing view into this one. */
    val HasRotation.quaternion: Quaternion get() = quaternion(yaw.toDouble(), pitch.toDouble())

    /** The rotation of a view with this yaw and pitch in degrees, whose head then leans to its right by [roll]. */
    fun quaternion(
        yaw: Double,
        pitch: Double,
        roll: Double = 0.0,
    ): Quaternion = around(UP, -yaw) * around(EAST, pitch) * around(SOUTH, roll)

    /** The right handed rotation around [axis] by an angle in degrees, or null when the axis is zero. */
    fun axisRotation(
        axis: Vec3,
        angle: Double,
    ): Quaternion? = axis.normalize()?.let { around(it, angle) }

    /** The facing of a view turned this way. A facing has no [roll], so that part is lost. */
    val Quaternion.rotation: Rotation get() = checkNotNull(SOUTH.rotate(this).rotation) { "A rotated unit vector is never zero." }

    /** How far a view turned this way leans to its right, in degrees. */
    val Quaternion.roll: Double
        get() {
            val level = rotation
            val side = EAST.rotate(this)
            return Math.toDegrees(atan2(side.dot(level.directionToWorld(UP)), side.dot(level.directionToWorld(EAST))))
        }

    /** The rotation that first turns by [first] and then by this one. */
    operator fun Quaternion.times(first: Quaternion): Quaternion {
        val a = normalize()
        val b = first.normalize()
        return unit(
            x = a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y,
            y = a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
            z = a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w,
            w = a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z,
        )
    }

    /** The rotation that undoes this one. */
    val Quaternion.inverse: Quaternion get() = unit(-x, -y, -z, w)

    /** The same rotation as a quaternion of length 1. */
    fun Quaternion.normalize(): Quaternion = unit(x, y, z, w)

    /** The rotation at [progress] on the shortest way to [to], turning at an even speed. */
    fun Quaternion.slerp(
        to: Quaternion,
        progress: Double,
    ): Quaternion {
        val a = normalize()
        val b = to.normalize()
        val cosine = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w
        // A quaternion and its negative are the same rotation; the one on this side is the short way.
        val sign = if (cosine < 0) -1.0 else 1.0
        val angle = acos(abs(cosine).coerceAtMost(1.0))
        // Between nearly equal rotations the sines vanish, and a straight line is as good.
        val straight = angle < 1e-6
        val start = if (straight) 1 - progress else sin((1 - progress) * angle) / sin(angle)
        val end = sign * if (straight) progress else sin(progress * angle) / sin(angle)
        return unit(a.x * start + b.x * end, a.y * start + b.y * end, a.z * start + b.z * end, a.w * start + b.w * end)
    }

    /** This vector turned by a rotation. */
    fun Vec3.rotate(by: Quaternion): Vec3 {
        val unit = by.normalize()
        val axis = Vec3(unit.x, unit.y, unit.z)
        val turn = axis.cross(this) * 2.0
        return this + turn * unit.w + axis.cross(turn)
    }

    /** This value moved around [pivot] by a rotation. Only the point moves: a facing stays as it is. */
    fun <T : HasVector> T.rotateAround(
        pivot: Vec3,
        by: Quaternion,
    ): T = moved((vector - pivot).rotate(by) + pivot)

    private fun around(
        unitAxis: Vec3,
        angle: Double,
    ): Quaternion {
        val sine = sinDegrees(angle / 2)
        return unit(unitAxis.x * sine, unitAxis.y * sine, unitAxis.z * sine, cosDegrees(angle / 2))
    }

    /** The quaternion of length 1 in this direction. Dividing by the largest part first keeps the squares in range. */
    private fun unit(
        x: Double,
        y: Double,
        z: Double,
        w: Double,
    ): Quaternion {
        val largest = finite(maxOf(maxOf(abs(x), abs(y)), maxOf(abs(z), abs(w))))
        require(largest > 0.0) { "A quaternion cannot be all zeros." }
        val length = largest * hypot(hypot(x / largest, y / largest), hypot(z / largest, w / largest))
        // Adding zero turns -0.0 into 0.0, since formulas would find those two unequal.
        return Quaternion(x / length + 0.0, y / length + 0.0, z / length + 0.0, w / length + 0.0)
    }

    private val EAST = Vec3(1.0, 0.0, 0.0)
    private val UP = Vec3(0.0, 1.0, 0.0)
    private val SOUTH = Vec3(0.0, 0.0, 1.0)
}

const val QUATERNION_TYPE_ID = "01a2ad5b2af172beb67d67d3c295d55e"
