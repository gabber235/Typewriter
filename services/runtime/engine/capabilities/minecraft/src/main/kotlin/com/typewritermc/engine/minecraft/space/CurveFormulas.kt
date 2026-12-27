package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.FacingFormulas.lerp
import com.typewritermc.engine.minecraft.space.FacingFormulas.rotation
import com.typewritermc.engine.minecraft.space.PlaceFormulas.inWorld
import com.typewritermc.engine.minecraft.space.PlaceFormulas.lerp
import com.typewritermc.engine.minecraft.space.PlaceFormulas.pose
import com.typewritermc.engine.minecraft.space.PlaceFormulas.vector
import com.typewritermc.engine.minecraft.space.PlaceFormulas.with
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider

/**
 * Smooth ways past several points, such as a camera path. Progress runs from 0 at the first point to 1 at the last and
 * stops at both. Every stretch between two points takes an equal share of it, however long the stretch is.
 */
@TypewriterFormulaProvider
object CurveFormulas {
    /** The point at [progress] on a smooth curve through every point, or null when there are none. */
    @TypewriterFormulaName("curve")
    fun List<Vec3>.alongVectors(progress: Double): Vec3? = if (isEmpty()) null else pointAt(stretchAt(progress))

    /** The pose at [progress] on a smooth curve through every pose, turning the short way round, or null when there are none. */
    @TypewriterFormulaName("curve")
    fun List<Pose>.alongPoses(progress: Double): Pose? {
        if (isEmpty()) return null
        val stretch = stretchAt(progress)
        val from = this[stretch.start].rotation
        val to = this[(stretch.start + 1).coerceAtMost(lastIndex)].rotation
        return map { it.vector }.pointAt(stretch).with(from.lerp(to, stretch.progress))
    }

    /**
     * The position at [progress] on a smooth curve through every position, turning the short way round, or null when there
     * are none or they lie in different worlds.
     */
    @TypewriterFormulaName("curve")
    fun List<Position>.alongPositions(progress: Double): Position? {
        val world = map { it.world }.distinct().singleOrNull() ?: return null
        return map { it.pose }.alongPoses(progress)?.inWorld(world)
    }

    /**
     * The point at [progress] on the Bezier curve from the first point to the last, which the points between pull on
     * without being passed, or null when there are none.
     */
    fun List<Vec3>.bezier(progress: Double): Vec3? {
        if (isEmpty()) return null
        val at = progress.coerceIn(0.0, 1.0)
        var points = this
        while (points.size > 1) points = points.zipWithNext { from, to -> from.lerp(to, at) }
        return points.single()
    }

    /** The way from the point at index [start] to the next, and how far along it. */
    private class Stretch(
        val start: Int,
        val progress: Double,
    )

    private fun List<*>.stretchAt(progress: Double): Stretch {
        val along = progress.coerceIn(0.0, 1.0) * lastIndex
        val start = along.toInt().coerceAtMost((lastIndex - 1).coerceAtLeast(0))
        return Stretch(start, along - start)
    }

    /** The Catmull Rom curve through these points; the outer points count twice, since nothing lies beyond them. */
    private fun List<Vec3>.pointAt(stretch: Stretch): Vec3 {
        fun near(step: Int) = this[(stretch.start + step).coerceIn(0, lastIndex)]

        fun along(part: (Vec3) -> Double) = catmullRom(part(near(-1)), part(near(0)), part(near(1)), part(near(2)), stretch.progress)
        return vec3(along { it.x }, along { it.y }, along { it.z })
    }

    /** From [start] at 0 to [end] at 1, leaving and arriving in the direction the points [before] and [after] give. */
    private fun catmullRom(
        before: Double,
        start: Double,
        end: Double,
        after: Double,
        t: Double,
    ): Double {
        val linear = end - before
        val square = 2 * before - 5 * start + 4 * end - after
        val cube = 3 * start - before - 3 * end + after
        return start + 0.5 * t * (linear + t * (square + t * cube))
    }
}
