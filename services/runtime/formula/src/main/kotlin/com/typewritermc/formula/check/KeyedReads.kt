package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.TypeUse

// A variable keeps a value for each of its keys. Named alone it takes every key from where the formula runs. After the
// dot of a value, as in `victim.coins`, it takes that value as the one key it fits, and the others as before.

/** The keys of the variable [id] that a value of [type] can be. None when [id] is no variable. */
internal fun Checker.keysTaking(
    id: ResourceId,
    type: TypeUse,
): Set<String> =
    environment
        .reference(id)
        ?.context
        .orEmpty()
        .filterValues { fits(type, normalize(it)) }
        .keys

/** What [name] reads after the dot of [target] when a stored reference says which variable it is, or null when none does. */
internal fun Checker.boundKeyedRead(
    target: CheckedExpression,
    name: Name,
    safe: Boolean,
    span: TextSpan,
): CheckedExpression? {
    val stored = referenceAt[name.span] ?: return null
    val id = stored.target
    if (id == null) {
        answer(name, NameMeaning.Deleted(name.text), keptFor(target.type.nonNull(), name.text))
        return Invalid(ERROR, span)
    }
    answer(name, NameMeaning.Resource(id), emptyList())
    // A target that gives no type has its own finding, as a missing type does.
    val value = environment.reference(id) ?: return Invalid(ERROR, span)
    val key = keyFor(target.type.nonNull(), id, name) ?: return Invalid(ERROR, span)
    referenceInputs(value, name.span, given = key)
    val throughNull = safe && target.type.isNullable
    val type = normalize(value.type)
    return ResourceRead(id, if (throughNull) type.orNull() else type, span, mapOf(key to target), throughNull)
}

/**
 * Offers the variables called [name] that are kept for a value like [target], so a commit can bind it to one. Null when
 * there are none, and while one of [functions] takes that value. [name] then means what it does without variables, so a
 * new variable never changes a formula that nobody edited.
 */
internal fun Checker.offeredKeyedRead(
    target: CheckedExpression,
    name: Name,
    functions: List<FormulaFunction>,
    span: TextSpan,
): CheckedExpression? {
    val type = target.type.nonNull()
    val candidates = keptFor(type, name.text)
    if (candidates.isEmpty()) return null
    if (functions.any { solvedBefore(it, type) != null }) {
        answer(name, NameMeaning.Provider, candidates)
        return null
    }
    answer(name, NameMeaning.Unknown, candidates)
    unknown(name, candidates)
    return Invalid(ERROR, span)
}

/** The variables scope calls [name] that take a value of [type] as a key. */
internal fun Checker.keptFor(
    type: TypeUse,
    name: String,
): List<ResourceId> = environment.inScope(name).filter { keysTaking(it, type).isNotEmpty() }

private fun Checker.keyFor(
    type: TypeUse,
    variable: ResourceId,
    name: Name,
): String? {
    val keys = keysTaking(variable, type)
    if (keys.isEmpty()) report(name.span, "formula_key_mismatch", "`${name.text}` is not kept for a ${shown(type)}")
    if (keys.size > 1) {
        val options = keys.joinToString(" or ") { "`$it`" }
        report(
            name.span,
            "formula_key_ambiguous",
            "A ${shown(type)} could be the $options of `${name.text}`, so this does not say which row",
        )
    }
    return keys.singleOrNull()
}
