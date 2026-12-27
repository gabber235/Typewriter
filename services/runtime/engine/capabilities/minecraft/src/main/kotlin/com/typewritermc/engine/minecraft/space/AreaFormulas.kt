package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.BlockFormulas.vector
import com.typewritermc.engine.minecraft.space.FacingFormulas.forward
import com.typewritermc.engine.minecraft.space.PlaceFormulas.isInRange
import com.typewritermc.engine.minecraft.space.PlaceFormulas.lerp
import com.typewritermc.engine.minecraft.space.PlaceFormulas.vector
import com.typewritermc.engine.minecraft.space.VectorFormulas.dot
import com.typewritermc.engine.minecraft.space.VectorFormulas.minus
import com.typewritermc.engine.minecraft.space.VectorFormulas.normalize
import com.typewritermc.engine.minecraft.space.VectorFormulas.plus
import com.typewritermc.engine.minecraft.space.VectorFormulas.times
import com.typewritermc.formula.TypewriterFormulaProvider
import kotlin.math.sqrt

/**
 * Boxes, spheres and what a ray meets. Areas have no world, so asking whether one holds a place takes the place's
 * `vector`, once its world is known to be the right one.
 */
@TypewriterFormulaProvider
object AreaFormulas {
    /** The box between two opposite corners, given in any order. */
    fun boxBetween(
        first: Vec3,
        second: Vec3,
    ): Box = Box(lowest(first, second), highest(first, second))

    /** The box that covers two blocks and all between them, both blocks whole. */
    fun blockBox(
        first: BlockVec,
        second: BlockVec,
    ): Box = first.box.union(second.box)

    /** The space this block takes up. */
    val HasBlock.box: Box get() = Box(vector, vector + ONE)

    val Box.center: Vec3 get() = min.lerp(max, 0.5)

    /** How many blocks the box measures along each axis. */
    val Box.size: Vec3 get() = max - min

    val Box.volume: Double get() = finite((max.x - min.x) * (max.y - min.y) * (max.z - min.z))

    /** Whether the box holds [point]: `point in box`. Its lowest sides belong to it and its highest do not. */
    operator fun Box.contains(point: Vec3): Boolean =
        point.x >= min.x &&
            point.x < max.x &&
            point.y >= min.y &&
            point.y < max.y &&
            point.z >= min.z &&
            point.z < max.z

    /** Whether the sphere holds [point], its surface included: `point in sphere`. */
    operator fun Sphere.contains(point: Vec3): Boolean = center.isInRange(point, radius)

    fun Box.move(offset: Vec3): Box = Box(min + offset, max + offset)

    fun Sphere.move(offset: Vec3): Sphere = Sphere(center + offset, radius)

    /** The box with every side moved out by a number of blocks, or in below zero; fails when nothing would be left. */
    fun Box.grow(blocks: Double): Box = Box(min - ONE * blocks, max + ONE * blocks)

    /** The smallest box that covers both. */
    fun Box.union(other: Box): Box = Box(lowest(min, other.min), highest(max, other.max))

    /** The box both share, or null when they share no space; boxes that only touch share none. */
    fun Box.intersection(other: Box): Box? {
        val low = highest(min, other.min)
        val high = lowest(max, other.max)
        return if (low.x < high.x && low.y < high.y && low.z < high.z) Box(low, high) else null
    }

    /** Whether both share space; boxes that only touch share none. */
    fun Box.overlaps(other: Box): Boolean = intersection(other) != null

    /** Whether both share a point. */
    fun Sphere.overlaps(other: Sphere): Boolean = center.isInRange(other.center, radius + other.radius)

    /** Whether the box reaches into the sphere or touches it. */
    fun Sphere.overlaps(box: Box): Boolean = box.closestPoint(center) in this

    /** The point of the box, its sides included, closest to [point]; a point inside is its own. */
    fun Box.closestPoint(point: Vec3): Vec3 =
        vec3(point.x.coerceIn(min.x, max.x), point.y.coerceIn(min.y, max.y), point.z.coerceIn(min.z, max.z))

    /** The line this looks along, from the point itself; a player's position is at their feet, not their eyes. */
    val Pose.ray: Ray get() = Ray(vector, forward)

    /** The line this looks along, from the point itself; a player's position is at their feet, not their eyes. */
    val Position.ray: Ray get() = Ray(vector, forward)

    /** The point a number of blocks along the ray. */
    fun Ray.at(distance: Double): Vec3 = origin + heading * distance

    /** Where the ray first meets [box], or null when it misses. */
    fun Ray.hit(box: Box): RayHit? {
        val towards = heading
        val slabs =
            listOf(
                slab(origin.x, towards.x, box.min.x, box.max.x, Vec3(1.0, 0.0, 0.0)),
                slab(origin.y, towards.y, box.min.y, box.max.y, Vec3(0.0, 1.0, 0.0)),
                slab(origin.z, towards.z, box.min.z, box.max.z, Vec3(0.0, 0.0, 1.0)),
            )
        // The ray is inside the box while it is between all three pairs of sides.
        val last = slabs.maxBy { it.enter }
        val exit = slabs.minOf { it.exit }
        return when {
            last.enter > exit || exit < 0 -> null
            last.enter < 0 -> RayHit(origin, 0.0, null)
            else -> RayHit(at(last.enter), last.enter + 0.0, last.normal)
        }
    }

    /** Where the ray first meets [sphere], or null when it misses. */
    fun Ray.hit(sphere: Sphere): RayHit? {
        if (origin in sphere) return RayHit(origin, 0.0, null)
        val toCenter = sphere.center - origin
        val along = toCenter.dot(heading)
        val beside = toCenter - heading * along
        val depth = sphere.radius * sphere.radius - beside.dot(beside)
        if (along < 0 || depth < 0) return null
        val distance = along - sqrt(depth)
        val point = at(distance)
        return RayHit(point, distance, (point - sphere.center).normalize())
    }

    /** The direction with length 1, so that a distance along the ray counts blocks. */
    private val Ray.heading: Vec3 get() = checkNotNull(direction.normalize()) { "A ray always has a direction." }

    /** When a ray is between two opposite sides of a box, in blocks along the ray, and the side it enters by. */
    private class Slab(
        val enter: Double,
        val exit: Double,
        val normal: Vec3,
    )

    private fun slab(
        origin: Double,
        heading: Double,
        min: Double,
        max: Double,
        axis: Vec3,
    ): Slab {
        if (heading == 0.0) {
            // It never crosses these sides, so it is between them all the way or not at all.
            val between = origin in min..max
            return if (between) {
                Slab(Double.NEGATIVE_INFINITY, Double.POSITIVE_INFINITY, axis)
            } else {
                Slab(Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, axis)
            }
        }
        val low = (min - origin) / heading
        val high = (max - origin) / heading
        return if (heading > 0) Slab(low, high, axis * -1.0) else Slab(high, low, axis)
    }

    private fun lowest(
        a: Vec3,
        b: Vec3,
    ): Vec3 = Vec3(minOf(a.x, b.x), minOf(a.y, b.y), minOf(a.z, b.z))

    private fun highest(
        a: Vec3,
        b: Vec3,
    ): Vec3 = Vec3(maxOf(a.x, b.x), maxOf(a.y, b.y), maxOf(a.z, b.z))

    private val ONE = Vec3(1.0, 1.0, 1.0)
}
