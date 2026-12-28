package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.TypeUse

// A variable keeps a value for each of its keys. Named alone it takes every key from what is called like it where the
// formula runs, so `coins` is short for `protagonist.coins`. After the dot of a value, as in `victim.coins`, it takes that
// value as the one key it fits, and the others as before. A live value and a function do the same with their context, so a
// creator never has to know which of these a name is.

/**
 * What the variable [value] called [name] takes its keys from, by key, besides the one [given] before a dot. A key the
 * place of the formula declares is not among them, since every read takes those by itself. One a chain brings along is
 * remembered as names are, so that an entry added later never makes the formula read another one.
 */
internal fun Checker.keysHere(
    value: ReferencedValue,
    name: Name,
    scope: Scope,
    given: String? = null,
): Map<String, CheckedExpression> {
    trace.stored = trace.stored || value.stored
    val keys = mutableMapOf<String, CheckedExpression>()
    for ((key, declared) in value.context.filterKeys { it != given }) {
        val type = normalize(declared)
        if (declares(key, type)) {
            trace.context += key
        } else {
            keys[key] = keyHere(Name(key, name.span), type, name, scope)
        }
    }
    return keys
}

/** The [type] that [scope] holds under the name [key], or null when it holds none. */
private fun Checker.givenKey(
    key: Name,
    type: TypeUse,
    scope: Scope,
): LocalRead? {
    val bound = scope.find(key.text) ?: return null
    val held = scope.known(ReadPart.given(bound.name)) ?: bound.type
    if (held == null || !fits(held, type)) return null
    if (bound.isContext) trace.context += bound.name
    return LocalRead(bound.name, held, key.span)
}

/** What is called [key] and is a [type] where [reader], a variable or a function, is named alone. */
internal fun Checker.keyHere(
    key: Name,
    type: TypeUse,
    reader: Name,
    scope: Scope,
): CheckedExpression {
    givenKey(key, type, scope)?.let { return it }
    val stored = keyAt[key.span to key.text]
    if (stored != null) {
        val read = rememberedKey(key, stored)?.let { asKnown(it, scope) } ?: return Invalid(ERROR, key.span)
        if (fits(read.type, type)) return read
    } else {
        eventField(key, scope)?.let { asKnown(it, scope) }?.takeIf { fits(it.type, type) }?.let { return it }
        val offered = outputsNamed(key.text, fields = true).filter { fits(typeOf(it, key, scope), type) }
        answer(key, NameMeaning.Unknown, emptyList(), offered, key = key.text)
        if (offered.isNotEmpty()) {
            unknown(key, emptyList(), offered)
            return Invalid(ERROR, key.span)
        }
    }
    report(
        key.span,
        "formula_context_unfillable",
        "`${reader.text}` needs a `${key.text}`, and nothing here gives one. Write whose it is, as in `someone.${reader.text}`",
    )
    return Invalid(ERROR, key.span)
}

/** What a [stored] key reads, or null when it reads nothing any more, which is reported or has its own finding. */
private fun Checker.rememberedKey(
    key: Name,
    stored: StoredReference,
): CheckedExpression? {
    val producer = stored.target
    val output = stored.output
    if (producer != null && output != null) {
        return (storedOutput(key, OutputName(producer, output), key = key.text) as? Named.Value)?.node
    }
    answer(key, NameMeaning.Deleted(key.text, output), emptyList(), key = key.text)
    return null
}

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
    scope: Scope,
    span: TextSpan,
): CheckedExpression? {
    val stored = referenceAt[name.span]?.takeIf { it.output == null } ?: return null
    val id = stored.target
    if (id == null) {
        answer(name, NameMeaning.Deleted(name.text), keptFor(target.type.nonNull(), name.text))
        return Invalid(ERROR, span)
    }
    answer(name, NameMeaning.Resource(id), emptyList())
    // A target that gives no type has its own finding, as a missing type does.
    val value = environment.reference(id) ?: return Invalid(ERROR, span)
    val key = keyFor(target.type.nonNull(), id, name) ?: return Invalid(ERROR, span)
    val others = keysHere(value, name, scope, given = key)
    val throughNull = safe && target.type.isNullable
    val type = normalize(value.type)
    return ResourceRead(id, if (throughNull) type.orNull() else type, span, others + (key to target), throughNull)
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
