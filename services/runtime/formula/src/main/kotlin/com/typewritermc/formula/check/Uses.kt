package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.TypeUse

// What is in a reusable book is there once for each of its uses, so from outside it is always read in one: `north_gate.open`.
// Inside the book its name alone is enough, and means what is in the same copy. The name of the book is the type of its uses,
// and `Gate.all` is every one of them.

/** Whether [id] is in a reusable book and the formula stands outside it. */
internal fun Checker.isOutsideUse(id: ResourceId): Boolean = environment.reusedIn(id)?.let { !environment.isInside(it) } == true

/** Whether a value of [type] is a use of the book that [id] is in. */
internal fun Checker.isInUse(
    id: ResourceId,
    type: TypeUse,
): Boolean = environment.bookOfUse(type)?.let { it == environment.reusedIn(id) } == true

/** Reports that [name] reads [id] without saying in which use, and tells whether that is so. */
internal fun Checker.needsUse(
    id: ResourceId,
    name: Name,
): Boolean {
    if (!isOutsideUse(id)) return false
    report(
        name.span,
        "formula_needs_use",
        "Every use of the book that has `${name.text}` has its own. Write whose it is, as in `some_use.${writtenName(name.text)}`",
    )
    return true
}

/** Reports that [name] is only a type here when its [value] is a reusable book, and tells whether that is so. */
internal fun Checker.isWholeBook(
    value: ReferencedValue,
    name: Name,
): Boolean {
    if (!value.isBook) return false
    report(
        name.span,
        "formula_book_alone",
        "`${name.text}` is a reusable book, not one use of it. Write `${writtenName(name.text)}.$ALL` for every use",
    )
    return true
}

/** What [id], which is called [name] and gives [value], is in the use that [target] gives. The rest of [call] gives its keys. */
internal fun Checker.readInUse(
    id: ResourceId,
    value: ReferencedValue,
    target: CheckedExpression,
    name: Name,
    call: CallSite,
): CheckedExpression {
    val throughNull = call.safe && target.type.isNullable
    trace.stored = true
    val read = ownRead(id, value, name, call) ?: return Invalid(ERROR, call.span)
    val inUse = read.copy(type = if (throughNull) read.type.orNull() else read.type, safe = read.safe || throughNull, use = target)
    val function = value.given ?: return inUse
    return if (call.arguments.isEmpty() &&
        call.expected?.nonNull()?.let { fits(inUse.type, it) } == true
    ) {
        inUse
    } else {
        invoke(inUse, function, call)
    }
}

/** What [id] gives before it is known in which use, or null when it cannot be read there. */
private fun Checker.ownRead(
    id: ResourceId,
    value: ReferencedValue,
    name: Name,
    call: CallSite,
): ResourceRead? =
    when {
        value.isBook || value.madeBy != null -> {
            madeUnnamed(name)
            null
        }

        value.given == null && call.arguments.isNotEmpty() -> {
            keyedRead(id, value, null, call) as? ResourceRead
        }

        else -> {
            ResourceRead(id, normalize(value.type), call.span, keysHere(value, name, call.scope))
        }
    }

/** `Gate.all`, where [name] is the reusable book [id] that [value] says the type of. */
internal fun Checker.everyUse(
    id: ResourceId,
    value: ReferencedValue,
    name: Name,
    span: TextSpan,
): CheckedExpression? {
    val from = environment.standsIn ?: return null
    answer(name, NameMeaning.Resource(id), emptyList())
    // Which uses there are is known once everything is published, as what is stored is.
    trace.stored = true
    return EveryUse(id, from, StandardTypes.list.use(listOf(normalize(value.type))), span)
}
