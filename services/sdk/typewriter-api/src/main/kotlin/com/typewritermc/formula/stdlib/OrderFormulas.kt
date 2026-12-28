package com.typewritermc.formula.stdlib

import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider
import com.typewritermc.formula.stdlib.NumberFormulas.compare

/**
 * Functions over any values `<` can compare. Equal items keep the order of the list, and of equal extremes the first
 * wins. A selector runs once per item.
 */
@TypewriterFormulaProvider
object OrderFormulas {
    /** The larger of two values. */
    fun <T : Comparable<T>> max(
        first: T,
        second: T,
    ): T = if (order(first, second) >= 0) first else second

    /** The smaller of two values. */
    fun <T : Comparable<T>> min(
        first: T,
        second: T,
    ): T = if (order(first, second) <= 0) first else second

    /** This value kept from [minimum] to [maximum], both included. */
    fun <T : Comparable<T>> T.clamp(
        minimum: T,
        maximum: T,
    ): T {
        require(order(minimum, maximum) <= 0) { "The minimum $minimum is above the maximum $maximum." }
        return min(max(this, minimum), maximum)
    }

    /** The items from the smallest to the largest. */
    @TypewriterFormulaName("sorted")
    fun <T : Comparable<T>> List<T>.inOrder(): List<T> = sortedWith(::order)

    /** The items from the largest to the smallest. */
    @TypewriterFormulaName("sortedDescending")
    fun <T : Comparable<T>> List<T>.inReverseOrder(): List<T> = sortedWith { first, second -> order(second, first) }

    /** The items from the smallest to the largest by what [selector] gives for each. */
    @TypewriterFormulaName("sortedBy")
    fun <T, K : Comparable<K>> List<T>.orderedBy(selector: (T) -> K): List<T> =
        keyed(selector).sortedWith { first, second -> order(first.key, second.key) }.map { it.item }

    /** The items from the largest to the smallest by what [selector] gives for each. */
    @TypewriterFormulaName("sortedByDescending")
    fun <T, K : Comparable<K>> List<T>.reverseOrderedBy(selector: (T) -> K): List<T> =
        keyed(selector).sortedWith { first, second -> order(second.key, first.key) }.map { it.item }

    /** The item with the smallest key, or null when the list is empty. */
    @TypewriterFormulaName("minByOrNull")
    fun <T, K : Comparable<K>> List<T>.smallestBy(selector: (T) -> K): T? =
        keyed(selector).minWithOrNull { first, second -> order(first.key, second.key) }?.item

    /** The item with the largest key, or null when the list is empty. */
    @TypewriterFormulaName("maxByOrNull")
    fun <T, K : Comparable<K>> List<T>.largestBy(selector: (T) -> K): T? =
        keyed(selector).maxWithOrNull { first, second -> order(first.key, second.key) }?.item

    private class Keyed<T, K>(
        val item: T,
        val key: K,
    )

    private fun <T, K> List<T>.keyed(selector: (T) -> K): List<Keyed<T, K>> = map { Keyed(it, selector(it)) }

    /** As `<` orders them. Kotlin orders boxed Doubles otherwise, with -0.0 below 0.0. */
    private fun <T : Comparable<T>> order(
        first: T,
        second: T,
    ): Int = if (first is Double && second is Double) first.compare(second) else first.compareTo(second)
}
