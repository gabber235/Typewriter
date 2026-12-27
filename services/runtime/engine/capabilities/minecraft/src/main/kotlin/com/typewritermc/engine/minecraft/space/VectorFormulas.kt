package com.typewritermc.engine.minecraft.space

import com.typewritermc.formula.TypewriterFormulaProvider
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

/**
 * Arithmetic on vectors. What moves a value works on every type with a vector and keeps its type, world and facing. An
 * operator is written out per type: one over a type parameter would become the explanation of every operator that
 * does not apply, such as adding a number to a Boolean.
 */
@TypewriterFormulaProvider
object VectorFormulas {
    /** This value moved by a number of blocks along each axis: `spawn.add(z = 2)`. */
    fun <T : HasVector> T.add(
        x: Double = 0.0,
        y: Double = 0.0,
        z: Double = 0.0,
    ): T = moved(vec3(this.x + x, this.y + y, this.z + z))

    fun <T : HasVector> T.withX(x: Double): T = moved(vec3(x, y, z))

    fun <T : HasVector> T.withY(y: Double): T = moved(vec3(x, y, z))

    fun <T : HasVector> T.withZ(z: Double): T = moved(vec3(x, y, z))

    /** This value at another point, keeping everything else it has. */
    fun <T : HasVector> T.at(point: Vec3): T = moved(point)

    operator fun Vec3.plus(offset: Vec3): Vec3 = add(offset.x, offset.y, offset.z)

    operator fun Pose.plus(offset: Vec3): Pose = add(offset.x, offset.y, offset.z)

    operator fun Location.plus(offset: Vec3): Location = add(offset.x, offset.y, offset.z)

    operator fun Position.plus(offset: Vec3): Position = add(offset.x, offset.y, offset.z)

    operator fun Vec3.minus(offset: Vec3): Vec3 = add(-offset.x, -offset.y, -offset.z)

    operator fun Pose.minus(offset: Vec3): Pose = add(-offset.x, -offset.y, -offset.z)

    operator fun Location.minus(offset: Vec3): Location = add(-offset.x, -offset.y, -offset.z)

    operator fun Position.minus(offset: Vec3): Position = add(-offset.x, -offset.y, -offset.z)

    operator fun Vec3.unaryMinus(): Vec3 = vec3(-x, -y, -z)

    operator fun Vec3.times(factor: Double): Vec3 = vec3(x * factor, y * factor, z * factor)

    operator fun Vec3.div(divisor: Double): Vec3 = vec3(x / divisor, y / divisor, z / divisor)

    /** This vector scaled along each axis on its own. */
    fun Vec3.scale(factors: Vec3): Vec3 = vec3(x * factors.x, y * factors.y, z * factors.z)

    val Vec3.length: Double get() = finite(hypot(hypot(x, z), y))

    val Vec3.lengthSquared: Double get() = dot(this)

    /** The length over the ground, leaving height out. */
    val Vec3.horizontalLength: Double get() = finite(hypot(x, z))

    /** The dot product: above zero when both point the same way, zero at a right angle. */
    fun Vec3.dot(other: Vec3): Double = finite(x * other.x + y * other.y + z * other.z)

    /** The vector at a right angle to both, by the right hand rule: east cross up is south. */
    fun Vec3.cross(other: Vec3): Vec3 = vec3(y * other.z - z * other.y, z * other.x - x * other.z, x * other.y - y * other.x)

    /** The vector of length 1 in this direction, or null for a zero vector. */
    fun Vec3.normalize(): Vec3? {
        // Dividing by the largest part first keeps the squares of very long and very short vectors in range.
        val largest = maxOf(abs(x), abs(y), abs(z))
        if (largest == 0.0) return null
        val scaled = vec3(x / largest, y / largest, z / largest)
        return scaled / scaled.length
    }

    /** The angle between two directions in degrees, from 0 to 180, or null when one of them is zero. */
    fun Vec3.angle(other: Vec3): Double? {
        val from = normalize() ?: return null
        val to = other.normalize() ?: return null
        return Math.toDegrees(atan2(from.cross(to).length, from.dot(to)))
    }

    /** The part of this vector that runs along [onto], or null when [onto] is zero. */
    fun Vec3.project(onto: Vec3): Vec3? {
        val along = onto.normalize() ?: return null
        return along * dot(along)
    }

    /** This vector bounced off a surface that faces [normal], or null when [normal] is zero. */
    fun Vec3.reflect(normal: Vec3): Vec3? {
        val into = project(normal) ?: return null
        return this - into * 2.0
    }
}
