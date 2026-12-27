package com.typewritermc.formula.eval

import com.typewritermc.formula.Deferred
import com.typewritermc.formula.FormulaFailure
import com.typewritermc.formula.NamedValue
import com.typewritermc.formula.RecordValue
import skirout.editor.v1.type_catalog.ValueLocation

/*
 * A stored set or map whose elements or keys hold formulas. Which of them are equal is known only once those have run,
 * so using the collection reads them first, and two that turn out equal fail it. A collection a formula builds is not
 * one of these: there, as in Kotlin, equal elements are one.
 */

/** The stored set at [at], its [elements] not yet read. */
internal class UnreadSet(
    elements: List<Any?>,
    val at: ValueLocation,
) : LinkedHashSet<Any?>(elements)

/** The stored map at [at], its keys not yet read. */
internal class UnreadMap(
    rows: List<Pair<Any?, Any?>>,
    val at: ValueLocation,
) : LinkedHashMap<Any?, Any?>(rows.toMap())

/** The set with every element read by [read]. */
internal fun UnreadSet.distinct(read: (Any?) -> Any?): Set<Any?> {
    val places = LinkedHashMap<Any?, ValueLocation>()
    forEach { places.claim(read(it), it.unread(), at) }
    return LinkedHashSet(places.keys)
}

/** The map with every key read by [read]; its values stay as they are. */
internal fun UnreadMap.distinct(read: (Any?) -> Any?): Map<Any?, Any?> {
    val places = LinkedHashMap<Any?, ValueLocation>()
    return entries.associateTo(LinkedHashMap()) { (key, value) ->
        val known = read(key)
        places.claim(known, key.unread(), at)
        known to value
    }
}

/** Takes [value] for the formula at [place], and fails there, or at the earlier formula, when it is taken already. */
private fun MutableMap<Any?, ValueLocation>.claim(
    value: Any?,
    place: ValueLocation?,
    collection: ValueLocation,
) {
    val earlier = putIfAbsent(value, place ?: collection) ?: return
    throw FailedEvaluation(FormulaFailure.Duplicate(place ?: earlier))
}

/** Where the first formula inside this value that is not a function sits, or null when it holds none. */
internal fun Any?.unread(): ValueLocation? =
    when (this) {
        is Deferred -> at.takeUnless { body }
        is RecordValue -> fields.values.firstNotNullOfOrNull { it.unread() }
        is NamedValue -> value.unread()
        is Collection<*> -> firstNotNullOfOrNull { it.unread() }
        is Map<*, *> -> entries.firstNotNullOfOrNull { (key, item) -> key.unread() ?: item.unread() }
        else -> null
    }
