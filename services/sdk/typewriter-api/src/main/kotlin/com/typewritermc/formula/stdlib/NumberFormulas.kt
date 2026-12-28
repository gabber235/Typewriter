package com.typewritermc.formula.stdlib

import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import java.math.BigDecimal
import java.math.RoundingMode

/**
 * Arithmetic, comparison and conversion of numbers. Arithmetic is checked: overflow, division by zero, a result that
 * is not finite and a narrowing conversion that does not fit fail the evaluation instead of wrapping. Kotlin's own
 * members of these names would wrap, so each function has another Kotlin name.
 */
@TypewriterFormulaProvider
object NumberFormulas {
    @TypewriterFormulaName("plus")
    fun Int.add(other: Int): Int = Math.addExact(this, other)

    @TypewriterFormulaName("minus")
    fun Int.subtract(other: Int): Int = Math.subtractExact(this, other)

    @TypewriterFormulaName("times")
    fun Int.multiply(other: Int): Int = Math.multiplyExact(this, other)

    @TypewriterFormulaName("div")
    fun Int.divide(other: Int): Int = Math.divideExact(this, other)

    @TypewriterFormulaName("rem")
    fun Int.remainder(other: Int): Int = this % other

    @TypewriterFormulaName("unaryMinus")
    fun Int.negate(): Int = Math.negateExact(this)

    @TypewriterFormulaName("compareTo")
    fun Int.compare(other: Int): Int = compareTo(other)

    /** The same number, with room for far larger ones. */
    @TypewriterFormulaName("toLong")
    fun Int.widen(): Long = toLong()

    /** The same number, as one that can have a fraction. */
    @TypewriterFormulaName("toDouble")
    fun Int.asDouble(): Double = toDouble()

    @TypewriterFormulaName("plus")
    fun Long.add(other: Long): Long = Math.addExact(this, other)

    @TypewriterFormulaName("minus")
    fun Long.subtract(other: Long): Long = Math.subtractExact(this, other)

    @TypewriterFormulaName("times")
    fun Long.multiply(other: Long): Long = Math.multiplyExact(this, other)

    @TypewriterFormulaName("div")
    fun Long.divide(other: Long): Long = Math.divideExact(this, other)

    @TypewriterFormulaName("rem")
    fun Long.remainder(other: Long): Long = this % other

    @TypewriterFormulaName("unaryMinus")
    fun Long.negate(): Long = Math.negateExact(this)

    @TypewriterFormulaName("compareTo")
    fun Long.compare(other: Long): Int = compareTo(other)

    /** The same number as an `Int`; fails when it is too large for one. */
    @TypewriterFormulaName("toInt")
    fun Long.narrow(): Int = Math.toIntExact(this)

    /** The same number, as one that can have a fraction. */
    @TypewriterFormulaName("toDouble")
    fun Long.asDouble(): Double = toDouble()

    @TypewriterFormulaName("plus")
    fun Double.add(other: Double): Double = finite(this + other)

    @TypewriterFormulaName("minus")
    fun Double.subtract(other: Double): Double = finite(this - other)

    @TypewriterFormulaName("times")
    fun Double.multiply(other: Double): Double = finite(this * other)

    @TypewriterFormulaName("div")
    fun Double.divide(other: Double): Double = finite(this / other)

    @TypewriterFormulaName("rem")
    fun Double.remainder(other: Double): Double = finite(this % other)

    @TypewriterFormulaName("unaryMinus")
    fun Double.negate(): Double = -this

    /** Orders by IEEE 754, as Kotlin's `<` on Double values does, so -0.0 and 0.0 are equal; no formula value is NaN. */
    @TypewriterFormulaName("compareTo")
    fun Double.compare(other: Double): Int = if (this == other) 0 else compareTo(other)

    /** The whole part of this number, toward zero; fails when it does not fit an Int. */
    @TypewriterFormulaName("toInt")
    fun Double.truncate(): Int {
        if (isNaN() || this <= Int.MIN_VALUE - 1.0 || this >= Int.MAX_VALUE + 1.0) throw ArithmeticException("$this does not fit an Int.")
        return toInt()
    }

    /** The number without its minus sign. */
    @TypewriterFormulaName("abs")
    fun Int.magnitude(): Int = Math.absExact(this)

    /** The number without its minus sign. */
    @TypewriterFormulaName("abs")
    fun Long.magnitude(): Long = Math.absExact(this)

    /** The number without its minus sign. */
    @TypewriterFormulaName("abs")
    fun Double.magnitude(): Double = Math.abs(this)

    /** The largest whole number not above this one. */
    fun Double.floor(): Double = Math.floor(this)

    /** The smallest whole number not below this one. */
    fun Double.ceil(): Double = Math.ceil(this)

    /** The nearest whole number; a half rounds away from zero, so 2.5 gives 3. */
    fun Double.round(): Double = if (isFinite()) BigDecimal(this).setScale(0, RoundingMode.HALF_UP).toDouble() else finite(this)

    /** How far this is on the way [from] a start [to] an end, from 0 to 1. */
    fun Int.progress(
        to: Int,
        from: Int = 0,
    ): Double = toLong().progress(to.toLong(), from.toLong())

    /** How far this is on the way [from] a start [to] an end, from 0 to 1. */
    fun Long.progress(
        to: Long,
        from: Long = 0,
    ): Double {
        requireForward(to > from)
        return Math.subtractExact(coerceIn(from, to), from).toDouble() / Math.subtractExact(to, from)
    }

    /** How far this is on the way [from] a start [to] an end, from 0 to 1. */
    fun Double.progress(
        to: Double,
        from: Double = 0.0,
    ): Double {
        requireForward(to > from)
        return finite(finite(this - from) / finite(to - from)).coerceIn(0.0, 1.0)
    }

    /** The value at [progress] on the way from [start] to [end]; a progress outside 0 to 1 goes past them. */
    fun lerp(
        start: Double,
        end: Double,
        progress: Double,
    ): Double = finite(start * (1 - progress) + end * progress)

    private fun requireForward(forward: Boolean) = require(forward) { "Progress needs an end above its start." }

    private fun finite(value: Double): Double {
        if (!value.isFinite()) throw FormulaFailureException(FormulaFailure.NotFinite)
        return value
    }
}
