package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.TypeUse

// A variable that holds fields gives a thing, such as one party. A thing says which one it is and holds nothing itself, so
// `club.bank` reads what is stored for that party at that moment, and `club.bank += 50` changes that one field of it.

/** What a thing gives by name: a field that is stored for it, or one of the keys that say which one it is. */
internal data class ThingPart(
    val type: TypeUse,
    val isKey: Boolean,
)

/** What a value of [type] gives by name when it is a thing of a variable, or null when it is none. */
internal fun Checker.thingParts(type: TypeUse): Map<String, ThingPart>? {
    val variable = environment.thingOf(type) ?: return null
    val value = environment.reference(variable) ?: return emptyMap()
    return value.fields.orEmpty().mapValues { (_, field) -> ThingPart(normalize(field), isKey = false) } +
        value.context.mapValues { (_, key) -> ThingPart(normalize(key), isKey = true) }
}

/** `club.bank` or `trip.club`, or null when [target] is no thing or has nothing called [name]. */
internal fun Checker.thingRead(
    target: CheckedExpression,
    name: Name,
    safe: Boolean,
    span: TextSpan,
): ThingRead? {
    val thing = target.type.nonNull()
    val variable = environment.thingOf(thing) ?: return null
    val part = thingParts(thing)?.get(name.text) ?: return null
    if (!part.isKey) trace.stored = true
    val type = if (safe && target.type.isNullable) part.type.orNull() else part.type
    return ThingRead(target, variable, name.text, part.isKey, safe, type, span)
}

/** The variable a change of [target] writes, or null once it is reported why nothing can be written there. */
internal fun Checker.writtenBy(
    target: CheckedExpression,
    span: TextSpan,
): ResourceId? {
    val asked = (target as? ResourceRead)?.asked ?: (target as? ThingRead)?.asked
    if (asked != null) {
        val whole = written(target.span).removeSuffix(".${asked.word}")
        report(span, "formula_not_writable", "A change is always to what is saved, so write `$whole` without `.${asked.word}`")
        return null
    }
    if (target is ResourceRead && target.id in writable.orEmpty()) return wholeWritten(target, span)
    if (target is ThingRead && !target.isKey) return target.variable
    refuse(target, span)
    return null
}

/** The variable [target] names, or null once it is reported that a thing is not changed as a whole. */
private fun Checker.wholeWritten(
    target: ResourceRead,
    span: TextSpan,
): ResourceId? {
    val fields = environment.reference(target.id)?.fields ?: return target.id
    val field = fields.keys.firstOrNull() ?: "field"
    val message = "A thing is changed one field at a time, as in `${written(target.span)}.$field = ...`"
    report(span, "formula_thing_replaced", message)
    return null
}

/** Reports why nothing can write [target]. */
private fun Checker.refuse(
    target: CheckedExpression,
    span: TextSpan,
) {
    if (target is ThingRead) {
        report(span, "formula_key_written", "`${target.name}` is a key: it says which one this is, so it never changes")
    } else if (target is ResourceRead && environment.reference(target.id)?.ofGame == true) {
        val message = "The game decides what `${written(target.span)}` is, so nothing can write it. An override can change it for a while."
        report(span, "formula_not_writable", message)
    } else if (target !is Invalid) {
        report(span, "formula_not_writable", "Only a stored variable can be changed here")
    }
}
