package com.typewritermc.engine.minecraft.space

import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import kotlin.math.floor
import kotlin.math.sin

/** [value], or a failed evaluation when it overflowed or has no answer, as the standard library's arithmetic does. */
internal fun finite(value: Double): Double {
    if (!value.isFinite()) throw FormulaFailureException(FormulaFailure.NotFinite)
    return value
}

/** A computed coordinate. Adding zero turns -0.0 into 0.0, since formulas would find those two unequal in a record. */
private fun coordinate(value: Double): Double = finite(value) + 0.0

/** A computed vector; fails the evaluation when a part of it is not finite. */
internal fun vec3(
    x: Double,
    y: Double,
    z: Double,
): Vec3 = Vec3(coordinate(x), coordinate(y), coordinate(z))

/** A computed facing in degrees, with its yaw from -180 up to 180 and its pitch no further than straight up or down. */
internal fun rotationOf(
    yaw: Double,
    pitch: Double,
): Rotation = Rotation(coordinate(wrapDegrees(yaw)).toFloat(), coordinate(pitch.coerceIn(-90.0, 90.0)).toFloat())

/** This value at [to]. The cast holds because every implementation of [HasVector.withVector] returns its own type. */
@Suppress("UNCHECKED_CAST")
internal fun <T : HasVector> T.moved(to: Vec3): T = withVector(to.x, to.y, to.z) as T

/** This value facing [to]. The cast holds because every implementation of [HasRotation.withRotation] returns its own type. */
@Suppress("UNCHECKED_CAST")
internal fun <T : HasRotation> T.facing(to: Rotation): T = withRotation(to.yaw, to.pitch) as T

/** This value at another block. The cast holds because every implementation of [HasBlock.withBlock] returns its own type. */
@Suppress("UNCHECKED_CAST")
internal fun <T : HasBlock> T.shifted(
    x: Int,
    y: Int,
    z: Int,
): T = withBlock(Math.addExact(this.x, x), Math.addExact(this.y, y), Math.addExact(this.z, z)) as T

/** The same angle from -180 up to, but not including, 180. */
internal fun wrapDegrees(degrees: Double): Double = (degrees + 180.0).mod(360.0) - 180.0

/**
 * The sine of an angle in degrees, exact at every quarter turn. Going through radians would leave a step along an axis
 * a hair off, and a hair below a whole number is another block.
 */
internal fun sinDegrees(degrees: Double): Double =
    when (val angle = degrees.mod(360.0)) {
        0.0, 180.0 -> 0.0
        90.0 -> 1.0
        270.0 -> -1.0
        else -> sin(Math.toRadians(angle))
    }

/** The cosine of an angle in degrees, exact at every quarter turn. */
internal fun cosDegrees(degrees: Double): Double = sinDegrees(degrees + 90.0)

/** The block coordinate [value] lies in, counting down below zero; fails when no block has it. */
internal fun blockCoordinate(value: Double): Int {
    val block = floor(value)
    if (block < Int.MIN_VALUE || block > Int.MAX_VALUE) throw ArithmeticException("$value does not fit a block coordinate.")
    return block.toInt()
}

/** The number at [progress] on the way from [start] to [end]; a progress outside 0 to 1 goes past them. */
internal fun between(
    start: Double,
    end: Double,
    progress: Double,
): Double = start * (1 - progress) + end * progress
