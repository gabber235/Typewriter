package com.typewritermc.formula.stdlib

import com.typewritermc.expression.operations.portableInstant
import com.typewritermc.formula.EvaluationTime
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.FormulaFailureException
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.types.MAX_PORTABLE_DURATION_MILLISECONDS
import java.math.BigDecimal
import java.math.BigInteger
import java.math.RoundingMode
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Instant

/**
 * Moments and the time between them. Both count whole milliseconds, so a result between two rounds to the nearest,
 * and one outside what every runtime can hold fails. Kotlin's own members of the operators keep nanoseconds and
 * saturate instead, so each function has another Kotlin name.
 */
@TypewriterFormulaProvider
object TimeFormulas {
    /** This moment. It stays the same during one evaluation. */
    fun now(
        @EvaluationTime now: Instant,
    ): Instant = now

    /** This many seconds. */
    val Int.seconds: Duration get() = duration(toBigDecimal(), SECOND)

    /** This many minutes. */
    val Int.minutes: Duration get() = duration(toBigDecimal(), MINUTE)

    /** This many hours. */
    val Int.hours: Duration get() = duration(toBigDecimal(), HOUR)

    /** This many times 24 hours, whatever the calendar does. */
    val Int.days: Duration get() = duration(toBigDecimal(), DAY)

    /** This many seconds. */
    val Long.seconds: Duration get() = duration(toBigDecimal(), SECOND)

    /** This many minutes. */
    val Long.minutes: Duration get() = duration(toBigDecimal(), MINUTE)

    /** This many hours. */
    val Long.hours: Duration get() = duration(toBigDecimal(), HOUR)

    /** This many times 24 hours, whatever the calendar does. */
    val Long.days: Duration get() = duration(toBigDecimal(), DAY)

    /** This many seconds. */
    val Double.seconds: Duration get() = duration(exact(), SECOND)

    /** This many minutes. */
    val Double.minutes: Duration get() = duration(exact(), MINUTE)

    /** This many hours. */
    val Double.hours: Duration get() = duration(exact(), HOUR)

    /** This many times 24 hours, whatever the calendar does. */
    val Double.days: Duration get() = duration(exact(), DAY)

    @TypewriterFormulaName("plus")
    fun Instant.after(duration: Duration): Instant = moment(toEpochMilliseconds().toBigInteger() + duration.whole)

    @TypewriterFormulaName("minus")
    fun Instant.before(duration: Duration): Instant = moment(toEpochMilliseconds().toBigInteger() - duration.whole)

    /** How long after [other] this is; below zero when it is earlier. */
    @TypewriterFormulaName("minus")
    fun Instant.since(other: Instant): Duration = duration((toEpochMilliseconds() - other.toEpochMilliseconds()).toBigDecimal())

    @TypewriterFormulaName("compareTo")
    fun Instant.compare(other: Instant): Int = compareTo(other)

    @TypewriterFormulaName("plus")
    fun Duration.add(other: Duration): Duration = duration((whole + other.whole).toBigDecimal())

    @TypewriterFormulaName("minus")
    fun Duration.subtract(other: Duration): Duration = duration((whole - other.whole).toBigDecimal())

    @TypewriterFormulaName("times")
    fun Duration.multiply(factor: Int): Duration = duration(factor.toBigDecimal(), whole)

    @TypewriterFormulaName("times")
    fun Duration.multiply(factor: Long): Duration = duration(factor.toBigDecimal(), whole)

    @TypewriterFormulaName("times")
    fun Duration.multiply(factor: Double): Duration = duration(factor.exact(), whole)

    @TypewriterFormulaName("div")
    fun Duration.divide(divisor: Int): Duration = divide(divisor.toBigDecimal())

    @TypewriterFormulaName("div")
    fun Duration.divide(divisor: Long): Duration = divide(divisor.toBigDecimal())

    @TypewriterFormulaName("div")
    fun Duration.divide(divisor: Double): Duration = divide(divisor.exact())

    /** How many times [other] fits in this. */
    @TypewriterFormulaName("div")
    fun Duration.ratio(other: Duration): Double {
        if (other == Duration.ZERO) throw FormulaFailureException(FormulaFailure.DivisionByZero)
        return whole.toDouble() / other.whole.toDouble()
    }

    @TypewriterFormulaName("unaryMinus")
    fun Duration.negate(): Duration = duration(-whole.toBigDecimal())

    @TypewriterFormulaName("compareTo")
    fun Duration.compare(other: Duration): Int = compareTo(other)

    /** All of this in seconds, so a minute and a half is 90. */
    val Duration.totalSeconds: Double get() = whole.toDouble() / SECOND.toDouble()

    private val SECOND = BigInteger.valueOf(1_000)
    private val MINUTE = BigInteger.valueOf(60_000)
    private val HOUR = BigInteger.valueOf(3_600_000)
    private val DAY = BigInteger.valueOf(86_400_000)
    private val LONGEST = MAX_PORTABLE_DURATION_MILLISECONDS.toBigDecimal()

    private val Duration.whole: BigInteger get() = inWholeMilliseconds.toBigInteger()

    private fun Double.exact(): BigDecimal {
        if (!isFinite()) throw FormulaFailureException(FormulaFailure.NotFinite)
        return BigDecimal(this)
    }

    private fun Duration.divide(divisor: BigDecimal): Duration {
        if (divisor.signum() == 0) throw FormulaFailureException(FormulaFailure.DivisionByZero)
        return duration(whole.toBigDecimal().divide(divisor, 0, RoundingMode.HALF_UP))
    }

    private fun duration(
        count: BigDecimal,
        unit: BigInteger = BigInteger.ONE,
    ): Duration {
        val milliseconds = (count * unit.toBigDecimal()).setScale(0, RoundingMode.HALF_UP)
        if (milliseconds.abs() > LONGEST) throw FormulaFailureException(FormulaFailure.Overflow)
        return milliseconds.toLong().milliseconds
    }

    private fun moment(milliseconds: BigInteger): Instant = portableInstant(milliseconds)
}
