package com.typewritermc.formula.stdlib

import com.typewritermc.formula.EvaluationRandom
import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import kotlin.random.Random
import kotlin.random.nextInt

/**
 * Choices by chance. Each draws from the stream of the evaluation calling it, so two rolls in one formula differ while the
 * same write rolls the same however often it is tried. Kotlin's own functions of these names would be shadowed by them, so
 * each function on a list has another Kotlin name.
 */
@TypewriterFormulaProvider
object RandomFormulas {
    /** A whole number from [min] to [max], both included. */
    fun random(
        min: Int,
        max: Int,
        @EvaluationRandom random: Random,
    ): Int {
        require(min <= max) { "Cannot roll from $min to $max." }
        return random.nextInt(min..max)
    }

    /** True this often: never for 0, always for 1, half of the time for 0.5. */
    fun chance(
        probability: Double,
        @EvaluationRandom random: Random,
    ): Boolean {
        require(probability in 0.0..1.0) { "A chance goes from 0 to 1, not $probability." }
        return random.nextDouble() < probability
    }

    /** One item, each as likely as the others, or null when the list is empty. */
    @TypewriterFormulaName("randomOrNull")
    fun <T> List<T>.anyOne(
        @EvaluationRandom random: Random,
    ): T? = randomOrNull(random)

    /** The same items in another order. */
    @TypewriterFormulaName("shuffled")
    fun <T> List<T>.inRandomOrder(
        @EvaluationRandom random: Random,
    ): List<T> = shuffled(random)

    /** [count] different items in a random order, or all of them when there are fewer. */
    @TypewriterFormulaName("sample")
    fun <T> List<T>.drawn(
        count: Int,
        @EvaluationRandom random: Random,
    ): List<T> {
        require(count >= 0) { "Cannot draw $count items." }
        return shuffled(random).take(count)
    }

    /**
     * One item, where a weight of 2 is twice as likely as a weight of 1. An item without a weight above 0 is never chosen,
     * and the answer is null when that leaves none.
     */
    @TypewriterFormulaName("weightedRandomOrNull")
    fun <T> List<T>.anyWeighted(
        weight: (T) -> Int,
        @EvaluationRandom random: Random,
    ): T? {
        val weighted = map { it to weight(it).toLong() }.filter { (_, share) -> share > 0 }
        if (weighted.isEmpty()) return null
        var left = random.nextLong(weighted.sumOf { (_, share) -> share })
        return weighted
            .first { (_, share) ->
                left -= share
                left < 0
            }.first
    }
}
