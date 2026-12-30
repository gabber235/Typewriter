package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.ResourceId
import com.typewritermc.types.function
import com.typewritermc.types.toTemplate
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.TypeUse

// A variable keeps a value for each of its keys, which are its parameters in order. Named alone it takes every key from
// what is called like it where the formula runs, so `coins` is short for `coins(protagonist)`. Called, as in
// `rank(guild, victim)`, it takes the keys the call gives and the others as before. A dot is a call whose first key stands
// before it, so `guild.rank(victim)` is the same. A Definition that gives a function takes the parameters of that one, so
// `club.members` is `members(club)`. A live value and a function do the same with their context, so a creator
// never has to know which of these a name is.

/**
 * What the variable [value] called [name] takes its keys from when it is named alone, by key. A key the
 * place of the formula declares is not among them, since every read takes those by itself. One a chain brings along is
 * remembered as names are, so that an entry added later never makes the formula read another one.
 */
internal fun Checker.keysHere(
    value: ReferencedValue,
    name: Name,
    scope: Scope,
): Map<String, CheckedExpression> {
    trace.stored = trace.stored || value.stored
    val keys = mutableMapOf<String, CheckedExpression>()
    for ((key, declared) in value.context) {
        val type = normalize(declared)
        if (scope.find(key)?.isContext != false && declares(key, type)) {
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

/** What a dot before this gives: the first key of a variable, or the first parameter of the function a Definition gives. */
private val ReferencedValue.first: Map.Entry<String, TypeUse>? get() = (given?.slots() ?: givenKeys).entries.firstOrNull()

/** The function a Definition gives, whose parameters a call of its name takes. */
internal val ReferencedValue.given: FunctionTypeUse? get() = type.function.takeUnless { stored }

/** Everything a call of this takes, by name. */
private val ReferencedValue.taken: Map<String, TypeUse> get() = given?.slots() ?: context

private fun FunctionTypeUse.slots(): Map<String, TypeUse> = (context + parameters).associate { it.name to it.type }

/** Whether a value of [type] before a dot can be what [id] takes first. */
internal fun Checker.takesFirst(
    id: ResourceId,
    type: TypeUse,
): Boolean =
    environment
        .reference(id)
        ?.first
        ?.let { fits(type, normalize(it.value)) } == true

/** What [call] reads when [callee] is bound to a variable, or null when it is not. */
internal fun Checker.keyedCall(
    callee: Name,
    call: CallSite,
): CheckedExpression? {
    if (callee.book == null && call.scope.find(callee.text) != null) return null
    val id = referenceAt[callee.span]?.takeIf { it.output == null }?.target ?: return null
    val value = environment.reference(id)?.takeIf { it.isKeyed && !isOutsideUse(id) } ?: return null
    answer(callee, NameMeaning.Resource(id), emptyList())
    return keyedRead(id, value, null, call)
}

/** Whether a call of [this] gives its keys. A Definition that gives a function is called with the parameters of that one. */
private val ReferencedValue.isKeyed: Boolean get() = stored || (context.isNotEmpty() && type != TYPE_VALUE && type.function == null)

/** Reads the variable [id] with the keys [call] gives, the first of them [receiver] when a dot wrote it. */
internal fun Checker.keyedRead(
    id: ResourceId,
    value: ReferencedValue,
    receiver: CheckedExpression?,
    call: CallSite,
): CheckedExpression {
    if (value.madeBy != null) return making(id, value, receiver, call)
    trace.stored = trace.stored || value.stored
    val type = normalize(value.type)
    val keys = value.context.map { (key, declared) -> FunctionParameterTemplate(name = key, type = normalize(declared).toTemplate()) }
    val trial =
        attempt(
            Signature(keys, emptyList(), type.toTemplate(), emptySet()),
            receiver,
            receiver?.type?.nonNull(),
            call.copy(expected = null),
        )
    absorb(trial.trace)
    if (trial.trace.problems.isNotEmpty()) return Invalid(ERROR, call.span, listOfNotNull(receiver) + trial.written(call.span))
    val throughNull = call.safe && receiver?.type?.isNullable == true
    val given = keys.map { it.name }.zip(trial.arguments.map { checkNotNull(it) }).toMap()
    return ResourceRead(id, if (throughNull) type.orNull() else type, call.span, given, throughNull)
}

/**
 * What [name] reads after the dot of [target], with the rest of [call], when a stored reference says which variable it
 * is, or null when none does.
 */
internal fun Checker.boundKeyedRead(
    target: CheckedExpression,
    name: Name,
    call: CallSite,
): CheckedExpression? {
    val stored = referenceAt[name.span]?.takeIf { it.output == null } ?: return null
    val id = stored.target
    val type = target.type.nonNull()
    if (id == null) {
        answer(name, NameMeaning.Deleted(name.text), keptFor(type, name.text))
        return Invalid(ERROR, call.span)
    }
    answer(name, NameMeaning.Resource(id), emptyList())
    // A target that gives no type has its own finding, as a missing type does.
    val value = environment.reference(id) ?: return Invalid(ERROR, call.span)
    if (target.type.isNullable && !call.safe) {
        readsNull(target)
        return Invalid(ERROR, call.span)
    }
    if (isInUse(id, type)) return readInUse(id, value, target, name, call)
    if (needsUse(id, name)) return Invalid(ERROR, call.span)
    if (!takesFirst(id, type)) {
        notFirst(target, name, value, call)
        return Invalid(ERROR, call.span)
    }
    val function = value.given ?: return keyedRead(id, value, target, call)
    return invoke(ResourceRead(id, normalize(value.type), name.span, keysHere(value, name, call.scope)), function, call, target)
}

/** Reports that [target] before the dot is not the first key of [variable], and what to write when it is another one. */
private fun Checker.notFirst(
    target: CheckedExpression,
    name: Name,
    variable: ReferencedValue,
    call: CallSite,
) {
    val type = target.type.nonNull()
    val first = variable.first?.key
    if (first == null && variable.madeBy != null) {
        madeUnnamed(name)
        return
    }
    if (first == null) {
        report(name.span, "formula_key_mismatch", "`${name.text}` has no keys. Write `${name.text}` alone")
        return
    }
    val meant =
        variable.taken.entries
            .firstOrNull { (_, key) -> fits(type, normalize(key)) }
            ?.key
    report(name.span, "formula_key_mismatch", misplaced(name, "key", variable.taken.keys.toList(), meant, target, call))
}

/**
 * That [target] before the dot is not the first [kind] of what [name] takes, and how to write the call when it is the one
 * called [meant] instead.
 */
internal fun Checker.misplaced(
    name: Name,
    kind: String,
    taken: List<String>,
    meant: String?,
    target: CheckedExpression,
    call: CallSite,
): String {
    val said = "The dot gives `${name.text}` its first $kind, `${taken.first()}`, and this is a ${shown(target.type.nonNull())}"
    if (meant == null) return said
    val others = call.arguments.map { written(it.span) }.iterator()
    val given =
        taken.map {
            when {
                it == meant -> written(target.span)
                others.hasNext() -> others.next()
                else -> it
            }
        }
    return "$said. Write `${name.text}(${given.joinToString()})`"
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
    arguments: List<CallArgument> = emptyList(),
): CheckedExpression? {
    val type = target.type.nonNull()
    val candidates = keptFor(type, name.text)
    if (candidates.isEmpty()) return null
    if (functions.any { solvedBefore(it, type) != null }) {
        answer(name, NameMeaning.Provider, candidates)
        return null
    }
    answer(name, NameMeaning.Unknown, candidates)
    unknown(name, candidates, keys = listOf(target.span) + arguments.map { it.span })
    return Invalid(ERROR, span)
}

/**
 * What a use shows as [name], when [type] is that of a use, else the variables scope calls [name] whose first key a value of
 * [type] can be. When there are none, those with another key
 * it can be, so that a name bound to one says what to write.
 */
private fun Checker.keptFor(
    type: TypeUse,
    name: String,
): List<ResourceId> {
    val shown = environment.bookOfUse(type)?.let { environment.shownOf(it)[name] }.orEmpty()
    if (shown.isNotEmpty()) return shown
    val called = environment.inScope(name)
    return called.filter { takesFirst(it, type) }.ifEmpty {
        called.filter { id ->
            environment
                .reference(id)
                ?.taken
                .orEmpty()
                .values
                .any { fits(type, normalize(it)) }
        }
    }
}
