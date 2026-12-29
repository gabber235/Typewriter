package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.Ordered
import com.typewritermc.types.named
import com.typewritermc.types.qualified
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

// Which of several overloads that all fit a call is the most specific. One is at least as specific as another when
// the other takes everything it takes. That compares the types they declare, not what the call solved them to: a
// generic overload fits every call exactly, which says nothing about how narrow it is.

/** An overload that fits a call, with the slot each of the call's written arguments fills. */
private class Candidate(
    val function: FormulaFunction,
    trial: Trial,
    isDotted: Boolean,
) {
    /** What decides first: the context, or the parameter a dot fills where there is no context. */
    val context: List<TypeTemplate> =
        function.signature.context
            .ifEmpty { function.signature.parameters.take(if (isDotted) 1 else 0) }
            .map { it.type }
    val slots: List<TypeTemplate> = context + trial.placed.map { function.callSignature.slots[it].type }
}

/**
 * The candidates no other beats. The context, which holds the receiver, decides first, and the arguments decide only
 * between candidates that take the same context. When those are the same too, a plain function beats a generic one.
 */
internal fun Checker.mostSpecific(
    candidates: List<Pair<FormulaFunction, Trial>>,
    isDotted: Boolean,
): List<Pair<FormulaFunction, Trial>> {
    val ranked = candidates.map { (function, trial) -> Candidate(function, trial, isDotted) }
    return candidates.filterIndexed { index, _ -> ranked.none { beats(it, ranked[index]) } }
}

private fun Checker.beats(
    one: Candidate,
    other: Candidate,
): Boolean =
    when {
        !takesAll(other, one, Candidate::context) -> false
        !takesAll(one, other, Candidate::context) -> true
        !takesAll(other, one, Candidate::slots) -> false
        !takesAll(one, other, Candidate::slots) -> true
        else -> one.function.typeParameters.isEmpty() && other.function.typeParameters.isNotEmpty()
    }

/** Whether [wide] takes every value [narrow] takes, in each of the slots [types] names. */
private fun Checker.takesAll(
    wide: Candidate,
    narrow: Candidate,
    types: Candidate.() -> List<TypeTemplate>,
): Boolean {
    val wanted = wide.types()
    val own = OpaqueParameters(narrow.function)
    val given = narrow.types().map { own.applied(it) ?: return false }
    if (given.size != wanted.size) return false
    val solved = mutableMapOf<ParameterKey, TypeUse>()
    val fits =
        given.zip(wanted).all { (type, slot) ->
            own.readings(type).any { reading ->
                val attempt = solved.toMutableMap()
                unify(slot, reading, attempt).also { if (it) solved += attempt }
            }
        }
    return fits &&
        wide.function.typeParameters.all { parameter ->
            val type = solved[parameter.key] ?: return@all true
            parameter.bounds.all { bound -> own.readings(type).any { meets(it, bound, solved) } }
        }
}

/**
 * The type parameters of [function] as types of their own, each different from every other type. All that is known of
 * a value of one is that it fits the parameter's bounds.
 */
private class OpaqueParameters(
    function: FormulaFunction,
) {
    private val types: Map<ParameterKey, TypeUse> =
        function.typeParameters.withIndex().associate { (index, parameter) ->
            parameter.key to TypeDefinitionId.qualified("formula", "opaque-$index").use()
        }
    private val bounds: Map<TypeUse, List<TypeUse>> =
        function.typeParameters.associate { parameter ->
            types.getValue(parameter.key) to parameter.bounds.mapNotNull { it.applied(types) }
        }

    fun applied(template: TypeTemplate): TypeUse? = template.applied(types)

    /** [type], and what else a value of it is known to be. */
    fun readings(type: TypeUse): List<TypeUse> =
        listOf(type) + bounds[type.nonNull()].orEmpty().map { if (type.isNullable) it.orNull() else it }
}

/** Whether [type] fits the [bound] of a type parameter, where [solved] holds the parameters the bound itself names. */
internal fun Checker.meets(
    type: TypeUse,
    bound: TypeTemplate,
    solved: Map<ParameterKey, TypeUse>,
): Boolean {
    if (bound.named?.definition == Ordered.id) return type.named?.definition == Ordered.id || ordered(type)
    val wanted = bound.applied(solved) ?: return true
    return fits(type, wanted)
}

/** Whether [type] has a `compareTo` for its own kind, so `<` works on it. Its Kotlin type is then Comparable too. */
private fun Checker.ordered(type: TypeUse): Boolean {
    val expanded = environment.expand(type)
    if (expanded == ERROR) return true
    return environment.functions("compareTo").any { function ->
        (function.signature.context + function.signature.parameters).let { slots ->
            slots.size == 2 && slots.all { it.type.applied(emptyMap()) == expanded }
        }
    }
}
