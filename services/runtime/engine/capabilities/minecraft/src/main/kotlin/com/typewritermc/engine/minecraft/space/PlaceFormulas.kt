package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.VectorFormulas.length
import com.typewritermc.engine.minecraft.space.VectorFormulas.minus
import com.typewritermc.formula.TypewriterFormulaProvider
import kotlin.math.hypot

/**
 * Changing between the spatial types, and comparing points. Two places in different worlds have no distance, so what
 * compares places answers null across worlds, while a yes or no question answers no. To compare the bare coordinates
 * of two worlds, ask each for its [vector].
 */
@TypewriterFormulaProvider
object PlaceFormulas {
    /** Only the coordinates, without world or facing. */
    val HasVector.vector: Vec3 get() = Vec3(x, y, z)

    /** The point without a facing. */
    val WorldPoint.location: Location get() = Location(world, x, y, z)

    /** The point and facing without a world. */
    val Position.pose: Pose get() = Pose(x, y, z, yaw, pitch)

    /** This value in another world, at the same coordinates. */
    fun Location.inWorld(world: World): Location = withWorld(world)

    /** This value in another world, at the same coordinates. */
    fun Position.inWorld(world: World): Position = withWorld(world)

    /** This value in another world, at the same coordinates. */
    fun BlockLocation.inWorld(world: World): BlockLocation = withWorld(world)

    /** These coordinates in a world. */
    fun Vec3.inWorld(world: World): Location = Location(world, x, y, z)

    /** These coordinates and this facing in a world. */
    fun Pose.inWorld(world: World): Position = Position(world, x, y, z, yaw, pitch)

    /** This block in a world. */
    fun BlockVec.inWorld(world: World): BlockLocation = BlockLocation(world, x, y, z)

    fun Vec3.with(rotation: Rotation): Pose = Pose(x, y, z, rotation.yaw, rotation.pitch)

    fun Pose.with(rotation: Rotation): Pose = facing(rotation)

    fun Location.with(rotation: Rotation): Position = Position(world, x, y, z, rotation.yaw, rotation.pitch)

    fun Position.with(rotation: Rotation): Position = facing(rotation)

    /** The way from [other] to here, or null across worlds. */
    operator fun WorldPoint.minus(other: WorldPoint): Vec3? = if (world == other.world) vector - other.vector else null

    fun Vec3.distance(other: Vec3): Double = (this - other).length

    /** The distance in blocks, or null across worlds. */
    fun WorldPoint.distance(other: WorldPoint): Double? = (this - other)?.length

    /** The distance over the ground, leaving height out. */
    fun Vec3.horizontalDistance(other: Vec3): Double = finite(hypot(x - other.x, z - other.z))

    /** The distance over the ground, leaving height out, or null across worlds. */
    fun WorldPoint.horizontalDistance(other: WorldPoint): Double? =
        if (world == other.world) vector.horizontalDistance(other.vector) else null

    /** Whether [other] is at most [range] blocks away. */
    fun Vec3.isInRange(
        other: Vec3,
        range: Double,
    ): Boolean = distance(other) <= range

    /** Whether [other] is in this world and at most [range] blocks away. */
    fun WorldPoint.isInRange(
        other: WorldPoint,
        range: Double,
    ): Boolean = distance(other)?.let { it <= range } ?: false

    /** The point at [progress] on the straight way to [to]; a progress outside 0 to 1 goes past the ends. */
    fun Vec3.lerp(
        to: Vec3,
        progress: Double,
    ): Vec3 = vec3(between(x, to.x, progress), between(y, to.y, progress), between(z, to.z, progress))

    /** The point at [progress] on the straight way to [to], or null across worlds. */
    fun Location.lerp(
        to: Location,
        progress: Double,
    ): Location? = if (world == to.world) moved(vector.lerp(to.vector, progress)) else null

    /** The point closest to [to], the first of equally close ones, or null when there are none. */
    fun List<Vec3>.nearest(to: Vec3): Vec3? = minByOrNull { it.distance(to) }

    /** The place closest to [to], the first of equally close ones, or null when none is in that world. */
    fun <T : WorldPoint> List<T>.nearest(to: WorldPoint): T? = filter { it.world == to.world }.minByOrNull { it.vector.distance(to.vector) }

    /** The point furthest from [from], the first of equally far ones, or null when there are none. */
    fun List<Vec3>.furthest(from: Vec3): Vec3? = maxByOrNull { it.distance(from) }

    /** The place furthest from [from], the first of equally far ones, or null when none is in that world. */
    fun <T : WorldPoint> List<T>.furthest(from: WorldPoint): T? =
        filter { it.world == from.world }.maxByOrNull { it.vector.distance(from.vector) }

    /** The points at most [range] blocks from [center], in the order of the list. */
    fun List<Vec3>.within(
        center: Vec3,
        range: Double,
    ): List<Vec3> = filter { it.isInRange(center, range) }

    /** The places in the world of [center] and at most [range] blocks from it, in the order of the list. */
    fun <T : WorldPoint> List<T>.within(
        center: WorldPoint,
        range: Double,
    ): List<T> = filter { it.isInRange(center, range) }
}
