package com.typewritermc.engine.minecraft.space

import com.typewritermc.engine.minecraft.space.PlaceFormulas.vector
import com.typewritermc.engine.minecraft.space.QuaternionFormulas.rotate
import com.typewritermc.engine.minecraft.space.VectorFormulas.cross
import com.typewritermc.engine.minecraft.space.VectorFormulas.div
import com.typewritermc.engine.minecraft.space.VectorFormulas.dot
import com.typewritermc.engine.minecraft.space.VectorFormulas.length
import com.typewritermc.engine.minecraft.space.VectorFormulas.normalize
import com.typewritermc.engine.minecraft.space.VectorFormulas.plus
import com.typewritermc.engine.minecraft.space.VectorFormulas.times
import com.typewritermc.engine.minecraft.space.VectorFormulas.unaryMinus
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.TypewriterType
import kotlin.math.abs

/**
 * Any mix of moving, turning, scaling and skewing: a four by four matrix without its fixed last row. The axes are its
 * columns, so each says where one block along that axis ends up, before [translation] moves everything.
 */
@TypewriterType(id = TRANSFORM_TYPE_ID)
data class Transform(
    val xAxis: Vec3,
    val yAxis: Vec3,
    val zAxis: Vec3,
    val translation: Vec3,
)

/**
 * Building, combining and applying transforms. In a product the right side applies first, as in Minecraft's own math;
 * [then] reads in the order things happen.
 */
@TypewriterFormulaProvider
object TransformFormulas {
    /** The transform that changes nothing. */
    fun identityTransform(): Transform = scaleTransform(Vec3(1.0, 1.0, 1.0))

    fun translationTransform(offset: Vec3): Transform = identityTransform().copy(translation = offset)

    /** Scales along each axis, away from the origin; use [around] to scale from another point. */
    fun scaleTransform(factors: Vec3): Transform =
        Transform(
            xAxis = Vec3(factors.x, 0.0, 0.0),
            yAxis = Vec3(0.0, factors.y, 0.0),
            zAxis = Vec3(0.0, 0.0, factors.z),
            translation = ORIGIN,
        )

    /** Turns around the origin; use [around] to turn around another point. */
    fun rotationTransform(rotation: Quaternion): Transform =
        Transform(
            xAxis = Vec3(1.0, 0.0, 0.0).rotate(rotation),
            yAxis = Vec3(0.0, 1.0, 0.0).rotate(rotation),
            zAxis = Vec3(0.0, 0.0, 1.0).rotate(rotation),
            translation = ORIGIN,
        )

    /** The transform that first applies [first] and then this one. */
    operator fun Transform.times(first: Transform): Transform =
        Transform(
            xAxis = transformDirection(first.xAxis),
            yAxis = transformDirection(first.yAxis),
            zAxis = transformDirection(first.zAxis),
            translation = transformPoint(first.translation),
        )

    /** The transform that first applies this one and then [next]. */
    fun Transform.then(next: Transform): Transform = next * this

    /** This transform with [pivot] as its origin, so the pivot moves only by the [Transform.translation]. */
    fun Transform.around(pivot: Vec3): Transform = translationTransform(pivot) * this * translationTransform(-pivot)

    /** Where a point ends up, the translation included. */
    fun Transform.transformPoint(point: Vec3): Vec3 = transformDirection(point) + translation

    /** What an offset or a direction becomes: turned, scaled and skewed, and never moved. */
    fun Transform.transformDirection(direction: Vec3): Vec3 = xAxis * direction.x + yAxis * direction.y + zAxis * direction.z

    /** This value with its point transformed. Only the point moves: a facing stays as it is. */
    fun <T : HasVector> T.transformedBy(transform: Transform): T = moved(transform.transformPoint(vector))

    /** The transform that undoes this one, or null when this one flattens space, so no point has one way back. */
    val Transform.inverse: Transform?
        get() {
            // Measured on axes of length 1, so a small scale is not mistaken for a flat one.
            val x = xAxis.normalize() ?: return null
            val y = yAxis.normalize() ?: return null
            val z = zAxis.normalize() ?: return null
            val volume = x.dot(y.cross(z))
            if (abs(volume) < FLAT) return null
            // The rows of the inverse; a transform holds columns.
            val first = y.cross(z) / volume / xAxis.length
            val second = z.cross(x) / volume / yAxis.length
            val third = x.cross(y) / volume / zAxis.length
            val turned =
                Transform(
                    xAxis = Vec3(first.x, second.x, third.x),
                    yAxis = Vec3(first.y, second.y, third.y),
                    zAxis = Vec3(first.z, second.z, third.z),
                    translation = ORIGIN,
                )
            return turned.copy(translation = -turned.transformDirection(translation))
        }

    private val ORIGIN = Vec3(0.0, 0.0, 0.0)

    /** The volume between three axes of length 1 below which rounding alone decides the inverse. */
    private const val FLAT = 1e-12
}

const val TRANSFORM_TYPE_ID = "01a2ad5b2b0971fe93ecb14e8412b771"
