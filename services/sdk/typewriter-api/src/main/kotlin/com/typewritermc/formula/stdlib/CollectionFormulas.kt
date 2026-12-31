package com.typewritermc.formula.stdlib

import com.typewritermc.formula.TypewriterFormulaName
import com.typewritermc.formula.TypewriterFormulaProvider

/**
 * List, set, map and Int range functions. Sums are checked like the arithmetic operators. Kotlin's own collection
 * functions of these names would hide or be shadowed by them, so each function has another Kotlin name.
 *
 * A range is not a list, as in Kotlin: `in` and [IntRange.isEmpty] look at its bounds only, and the functions that walk
 * it call their lambda once per item, so a walk costs steps per item while the range itself costs none. Its `toList` is
 * a core function, since it must check the steps left before it builds the list.
 */
@TypewriterFormulaProvider
object CollectionFormulas {
    /** A list with nothing in it. */
    @TypewriterFormulaName("emptyList")
    fun <T> noItems(): List<T> = emptyList()

    /** How many items it has. */
    @TypewriterFormulaName("size")
    val <T> List<T>.itemCount: Int get() = size

    /** Whether there is nothing in it. */
    @TypewriterFormulaName("isEmpty")
    fun <T> List<T>.hasNoItems(): Boolean = isEmpty()

    /** Whether [item] is in it. */
    @TypewriterFormulaName("contains")
    fun <T> List<T>.includes(item: T): Boolean = item in this

    /** The item at [index], or null when the list has no such item. */
    @TypewriterFormulaName("get")
    fun <T> List<T>.itemAt(index: Int): T? = getOrNull(index)

    /** The first item, or null when there is none. */
    @TypewriterFormulaName("firstOrNull")
    fun <T> List<T>.firstItem(): T? = firstOrNull()

    /** The list without repeats, keeping the first of each equal item. */
    @TypewriterFormulaName("distinct")
    fun <T> List<T>.withoutRepeats(): List<T> = distinct()

    /** Does [action] once for each item, in order. */
    @TypewriterFormulaName("forEach")
    fun <T> List<T>.visit(action: (T) -> Unit): Unit = forEach(action)

    /** Does [action] once for each item, in order. */
    @TypewriterFormulaName("forEach")
    fun <T> Set<T>.visit(action: (T) -> Unit): Unit = forEach(action)

    /** Does [action] once for each number, in order. */
    @TypewriterFormulaName("forEach")
    fun IntRange.visit(action: (Int) -> Unit): Unit = forEach(action)

    /**
     * Everything reached from this by going to the [next] one again and again, the nearest first and each once. This itself
     * is among them only when something leads back to it.
     */
    @TypewriterFormulaName("follow")
    fun <T> T.reachedOneByOne(next: (T) -> T?): List<T> = reached { listOfNotNull(next(it)) }

    /** Everything reached from this by going to each of the [next] ones again and again, the nearest first and each once. */
    @TypewriterFormulaName("follow")
    fun <T> T.reached(next: (T) -> List<T>): List<T> {
        val found = LinkedHashSet<T>()
        val open = ArrayDeque(listOf(this))
        while (open.isNotEmpty()) open += next(open.removeFirst()).filter(found::add)
        return found.toList()
    }

    /** A list of what [transform] makes of each item, in order. */
    @TypewriterFormulaName("map")
    fun <T, R> List<T>.mapped(transform: (T) -> R): List<R> = map(transform)

    /** Only the items for which [predicate] holds. */
    @TypewriterFormulaName("filter")
    fun <T> List<T>.kept(predicate: (T) -> Boolean): List<T> = filter(predicate)

    /** How many items [predicate] holds for. */
    @TypewriterFormulaName("count")
    fun <T> List<T>.counted(predicate: (T) -> Boolean): Int = count(predicate)

    /** Whether [predicate] holds for at least one item. */
    @TypewriterFormulaName("any")
    fun <T> List<T>.anyItem(predicate: (T) -> Boolean): Boolean = any(predicate)

    /** Whether [predicate] holds for every item. */
    @TypewriterFormulaName("all")
    fun <T> List<T>.everyItem(predicate: (T) -> Boolean): Boolean = all(predicate)

    /** What [selector] gives for each item, added up. */
    @TypewriterFormulaName("sumOf")
    fun <T> List<T>.summed(selector: (T) -> Int): Int = fold(0) { total, item -> Math.addExact(total, selector(item)) }

    /** Goes through the items in order: [operation] makes the next value from the one so far, starting at [initial]. */
    @TypewriterFormulaName("fold")
    fun <T, R> List<T>.folded(
        initial: R,
        operation: (total: R, item: T) -> R,
    ): R = fold(initial, operation)

    /** The first [count] items, or all of them when there are fewer. */
    @TypewriterFormulaName("take")
    fun <T> List<T>.firstItems(count: Int): List<T> {
        require(count >= 0) { "Cannot take $count items." }
        return take(count)
    }

    /** The last [count] items, or all of them when there are fewer. */
    @TypewriterFormulaName("takeLast")
    fun <T> List<T>.lastItems(count: Int): List<T> {
        require(count >= 0) { "Cannot take $count items." }
        return takeLast(count)
    }

    /** The items after the first [count]. */
    @TypewriterFormulaName("drop")
    fun <T> List<T>.withoutFirst(count: Int): List<T> {
        require(count >= 0) { "Cannot drop $count items." }
        return drop(count)
    }

    @TypewriterFormulaName("plus")
    fun <T> List<T>.joined(other: List<T>): List<T> = this + other

    /** Whether [item] is in it. */
    @TypewriterFormulaName("contains")
    fun <T> Set<T>.holds(item: T): Boolean = item in this

    /** Whether the map has [key]; `key in map`. */
    @TypewriterFormulaName("contains")
    fun <K, V> Map<K, V>.holdsKey(key: K): Boolean = key in this

    /** The value at [key], or null when the map has none. */
    @TypewriterFormulaName("get")
    fun <K, V> Map<K, V>.valueAt(key: K): V? = this[key]

    /** How many values it holds. */
    @TypewriterFormulaName("size")
    val <K, V> Map<K, V>.entryCount: Int get() = size

    /** Whether there is a value under [key]. */
    @TypewriterFormulaName("containsKey")
    fun <K, V> Map<K, V>.hasKey(key: K): Boolean = key in this

    /** Every key, as a list. */
    @TypewriterFormulaName("keys")
    val <K, V> Map<K, V>.keyList: List<K> get() = keys.toList()

    /** Every value, in the order of the keys. */
    @TypewriterFormulaName("values")
    val <K, V> Map<K, V>.valueList: List<V> get() = values.toList()

    /** `1..4`: every Int from the receiver to [last], both included; empty when [last] is smaller. */
    @TypewriterFormulaName("rangeTo")
    fun Int.through(last: Int): IntRange = this..last

    /** Whether [value] lies between its two ends, or is one of them. */
    @TypewriterFormulaName("contains")
    fun IntRange.spans(value: Int): Boolean = value in this

    /** Whether there is nothing in it. */
    @TypewriterFormulaName("isEmpty")
    fun IntRange.spansNothing(): Boolean = isEmpty()

    /** A list of what [transform] makes of each number, in order. */
    @TypewriterFormulaName("map")
    fun <R> IntRange.mapped(transform: (Int) -> R): List<R> = map(transform)

    /** Only the numbers for which [predicate] holds. */
    @TypewriterFormulaName("filter")
    fun IntRange.kept(predicate: (Int) -> Boolean): List<Int> = filter(predicate)

    /** How many numbers [predicate] holds for. */
    @TypewriterFormulaName("count")
    fun IntRange.counted(predicate: (Int) -> Boolean): Int = count(predicate)

    /** Whether [predicate] holds for at least one number. */
    @TypewriterFormulaName("any")
    fun IntRange.anyItem(predicate: (Int) -> Boolean): Boolean = any(predicate)

    /** Whether [predicate] holds for every number. */
    @TypewriterFormulaName("all")
    fun IntRange.everyItem(predicate: (Int) -> Boolean): Boolean = all(predicate)

    /** What [selector] gives for each number, added up. */
    @TypewriterFormulaName("sumOf")
    fun IntRange.summed(selector: (Int) -> Int): Int = fold(0) { total, item -> Math.addExact(total, selector(item)) }

    /** Goes through the numbers in order: [operation] makes the next value from the one so far, starting at [initial]. */
    @TypewriterFormulaName("fold")
    fun <R> IntRange.folded(
        initial: R,
        operation: (total: R, item: Int) -> R,
    ): R = fold(initial, operation)
}
