package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.Ordered
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Call
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.Lambda
import com.typewritermc.formula.syntax.ListLiteral
import com.typewritermc.formula.syntax.Literal
import com.typewritermc.formula.syntax.LiteralValue
import com.typewritermc.formula.syntax.MapLiteral
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.NameBinding
import com.typewritermc.formula.syntax.Shorthand
import com.typewritermc.formula.syntax.StringTemplate
import com.typewritermc.formula.syntax.TemplatePart
import com.typewritermc.formula.syntax.Unary
import com.typewritermc.types.functionUse
import com.typewritermc.types.named
import com.typewritermc.types.parameterKeys
import com.typewritermc.types.toTemplate
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.FunctionTypeUse
import skirout.editor.v1.type_catalog.ParameterKey
import skirout.editor.v1.type_catalog.TypeParameter
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse

// Calls: each candidate checks in a trace of its own, and the most specific one that fits wins, as Overloads.kt ranks
// them. A call solves its own type parameters from its receiver, its arguments and the expected type.

/** What a call can call: a formula function's signature, or a function value's type with no type parameters. */
internal class Signature(
    val context: List<FunctionParameterTemplate>,
    val parameters: List<FunctionParameterTemplate>,
    val result: TypeTemplate,
    val defaulted: Set<String>,
    val typeParameters: List<TypeParameter> = emptyList(),
) {
    val slots: List<FunctionParameterTemplate> get() = context + parameters
}

internal val FormulaFunction.callSignature: Signature
    get() = Signature(signature.context, signature.parameters, signature.result, defaulted, typeParameters)

internal val FunctionTypeUse.callSignature: Signature
    get() {
        val template = (TypeUse.FunctionWrapper(this).toTemplate() as TypeTemplate.FunctionWrapper).value
        return Signature(template.context, template.parameters, template.result, emptySet())
    }

/** One argument of a call: written in the source, or already checked, such as a `when` subject. */
internal sealed interface CallArgument {
    val name: Name?
    val span: TextSpan

    data class Written(
        override val name: Name?,
        val value: Expression,
        override val span: TextSpan,
    ) : CallArgument

    data class Given(
        val node: CheckedExpression,
    ) : CallArgument {
        override val name: Name? get() = null
        override val span: TextSpan get() = node.span
    }
}

/**
 * One call as checked: its [arguments], the type [expected] of it (null when nothing is), where it stands, the
 * [scope] it reads, and whether it is [safe], written with `?.` so a null receiver makes it null. [name] is what the
 * source calls it by, which no operator has.
 */
internal data class CallSite(
    val arguments: List<CallArgument>,
    val expected: TypeUse?,
    val span: TextSpan,
    val scope: Scope,
    val safe: Boolean = false,
    val name: Name? = null,
)

/**
 * One candidate checked against a call: the argument per slot, the slot [placed] for each argument the call wrote (-1
 * for one with no place), the solved type parameters and the result.
 */
internal class Trial(
    val arguments: List<CheckedExpression?>,
    val placed: List<Int>,
    val solved: Map<ParameterKey, TypeUse>,
    val result: TypeUse,
    val trace: Trace,
    val receiverFits: Boolean,
)

/**
 * What one pass over a candidate has placed and solved so far. The arguments of the slots in [first] are checked before
 * anything else solves a type parameter.
 */
private class CallState(
    val signature: Signature,
    val first: List<Int> = emptyList(),
) {
    val slots = signature.slots
    val solved = mutableMapOf<ParameterKey, TypeUse>()
    val assigned = arrayOfNulls<CallArgument>(slots.size)
    val checked = arrayOfNulls<CheckedExpression>(slots.size)
    var receiverFits = true

    /** The slots whose argument did not fit what was solved before it, in the order they were checked. */
    val misfits = mutableListOf<Int>()

    /** The context slots and the parameters nothing fills yet, where a receiver takes the first of all. */
    fun open(hasReceiver: Boolean): Pair<List<Int>, List<Int>> =
        slots.indices.filter { assigned[it] == null && !(it == 0 && hasReceiver) }.partition { it < signature.context.size }
}

/**
 * Checks [call] of [signature]. An argument can be wider than what an earlier one, the receiver or the expected type made
 * of a type parameter, as `someone` is in `pick(npc, someone)`. The call is then checked again with such arguments first,
 * so the order they are written in does not matter. The widest one moves forward each time, which bounds the passes. When
 * no order fits, the first pass explains why.
 */
internal fun Checker.attempt(
    signature: Signature,
    receiver: CheckedExpression?,
    receiverType: TypeUse?,
    call: CallSite,
): Trial {
    var state = CallState(signature)
    val written = pass(state, receiver, receiverType, call)
    repeat(call.arguments.size) {
        if (state.misfits.isEmpty()) return written
        state = CallState(signature, first = state.misfits + state.first.filterNot { it in state.misfits })
        val reordered = pass(state, receiver, receiverType, call)
        if (reordered.trace.problems.isEmpty()) return if (holds(state, reordered, receiverType, call.expected)) reordered else written
    }
    return written
}

/**
 * Whether [trial] stands with its type parameters as they ended up. A type argument is invariant, so a list of Npc bound
 * before `T` became an Entity does not fit a `List<T>` any more. A null alone gives a type parameter no type.
 */
private fun Checker.holds(
    state: CallState,
    trial: Trial,
    receiverType: TypeUse?,
    expected: TypeUse?,
): Boolean {
    if (trial.solved.values.any(TypeUse::mentionsError)) return false
    if (expected != null && !fits(trial.result, expected)) return false
    return trial.arguments.withIndex().all { (index, argument) ->
        val given = (if (index == 0) receiverType else null) ?: argument?.type ?: return@all true
        val wanted = state.slots[index].type.applied(trial.solved)
        wanted != null && fits(given, wanted)
    }
}

/**
 * Checks [call] once, in a trace of its own: [receiver] fills the first slot, named arguments their
 * slot, extra positional arguments the context slots in order and the rest the parameters, and what is left of the
 * context is what is called like it here.
 */
private fun Checker.pass(
    state: CallState,
    receiver: CheckedExpression?,
    receiverType: TypeUse?,
    call: CallSite,
): Trial {
    val (arguments, expected, span, scope) = call
    val signature = state.signature
    val trace =
        forked {
            assign(state, receiver != null, arguments)
            for (index in state.first) checkArgument(state, index, scope)
            if (receiver != null) bindReceiver(state, receiver, receiverType ?: receiver.type, call)
            solve(state, expected, scope)
            complete(state, receiver != null, call)
            checkBounds(signature.typeParameters, state.solved, span)
        }
    return Trial(
        state.checked.toList(),
        arguments.map { argument -> state.assigned.indexOfFirst { it === argument } },
        state.solved,
        signature.result.applied(state.solved) ?: ERROR,
        trace,
        state.receiverFits,
    )
}

private fun Checker.bindReceiver(
    state: CallState,
    receiver: CheckedExpression,
    type: TypeUse,
    call: CallSite,
) {
    val first = state.slots.firstOrNull()
    if (first != null && unify(first.type, type, state.solved)) {
        state.checked[0] = receiver
        return
    }
    state.receiverFits = false
    // What Kotlin calls `this` has no name to tell a creator.
    val message =
        if (first == null || first.name == KOTLIN_RECEIVER || call.name == null) {
            "This does not apply to ${shown(type)}"
        } else {
            val meant = state.slots.firstOrNull { unify(it.type, type, state.solved.toMutableMap()) }?.name
            misplaced(call.name, "value", state.slots.map { it.name }, meant, receiver, call)
        }
    report(receiver.span, "formula_type_mismatch", message)
}

private const val KOTLIN_RECEIVER = "this"

/** Places each argument at its slot: by name, else positionally, extra positional ones filling context slots first. */
private fun Checker.assign(
    state: CallState,
    hasReceiver: Boolean,
    arguments: List<CallArgument>,
) {
    val slots = state.slots
    val assigned = state.assigned
    val positional = mutableListOf<CallArgument>()
    for (argument in arguments) {
        val name = argument.name
        if (name == null) {
            positional += argument
            continue
        }
        val index = slots.indexOfFirst { it.name == name.text }
        when {
            index < 0 || (index == 0 && hasReceiver) -> {
                report(
                    name.span,
                    "formula_unknown_parameter",
                    "There is no parameter `${name.text}`",
                )
            }

            assigned[index] != null -> {
                report(argument.span, "formula_argument_twice", "`${name.text}` is given twice")
            }

            else -> {
                assigned[index] = argument
            }
        }
    }
    val (freeContext, freeParameters) = state.open(hasReceiver)
    val targets = freeContext.take((positional.size - freeParameters.size).coerceAtLeast(0)) + freeParameters
    positional.forEachIndexed { position, argument ->
        val index = targets.getOrNull(position)
        if (index ==
            null
        ) {
            report(argument.span, "formula_too_many_arguments", "This call takes no more arguments")
        } else {
            assigned[index] = argument
        }
    }
}

/** Checks the arguments that are left by [ArgumentRank], with the expected type after the rigid ones. */
private fun Checker.solve(
    state: CallState,
    expected: TypeUse?,
    scope: Scope,
) {
    val (first, later) =
        state.assigned.indices
            .filter { state.assigned[it] != null && it !in state.first }
            .map { it to rank(state.assigned[it]!!, state.slots[it].type) }
            .sortedBy { (_, rank) -> rank }
            .partition { (_, rank) -> rank == ArgumentRank.Rigid }
    for ((index, _) in first) checkArgument(state, index, scope)
    val signature = state.signature
    if (expected != null && signature.result.applied(state.solved) == null) solveFromExpected(signature, expected, state.solved)
    for ((index, _) in later) checkArgument(state, index, scope)
}

/** Checks the argument at the slot [index]. A function takes its types from the other arguments, so it is never a misfit. */
private fun Checker.checkArgument(
    state: CallState,
    index: Int,
    scope: Scope,
) {
    val slot = state.slots[index].type
    val constrained = slot !is TypeTemplate.FunctionWrapper && slot.parameterKeys().any { it in state.solved }
    val problems = trace.problems.size
    state.checked[index] = argument(state.assigned[index]!!, slot, state.solved, scope)
    if (constrained && trace.problems.size > problems) state.misfits += index
}

/**
 * Solves the type parameters of the result from the [expected] type. A bounded parameter is never null, so a nullable
 * target must not make it so: `max(1, 2)` for an Int? is an Int. A target outside the bounds is no answer for it
 * either, while a value of the parameter may still fit there, so then the arguments solve it when they can.
 */
private fun Checker.solveFromExpected(
    signature: Signature,
    expected: TypeUse,
    solved: MutableMap<ParameterKey, TypeUse>,
) {
    val result = (signature.result as? TypeTemplate.NullableWrapper)?.value?.value ?: signature.result
    val bounded = signature.typeParameters.firstOrNull { it.key == result.parameter && it.bounds.isNotEmpty() }
    if (bounded == null) {
        unify(signature.result, expected, solved)
        return
    }
    val wanted = expected.nonNull()
    val argumentsSolveIt = signature.slots.any { bounded.key in it.type.parameterKeys() }
    if (argumentsSolveIt && !bounded.bounds.all { meets(wanted, it, solved) }) return
    unify(result, wanted, solved)
}

/** Fills the context slots left open with what is called like them, then reports missing parameters and type parameters left unsolved. */
private fun Checker.complete(
    state: CallState,
    hasReceiver: Boolean,
    call: CallSite,
) {
    val span = call.span
    val signature = state.signature
    val (openContext, openParameters) = state.open(hasReceiver)
    for (index in openContext) state.checked[index] = fill(state.slots[index], state, call)
    for (name in openParameters.map { state.slots[it].name }.filterNot { it in signature.defaulted }) {
        report(span, "formula_missing_argument", "`$name` is missing")
    }
    val free = (state.slots.map { it.type } + signature.result).flatMap { it.parameterKeys() }.filterNot { it in state.solved }
    if (free.isNotEmpty() && trace.problems.isEmpty()) {
        report(span, "formula_cannot_infer", "The types of this call cannot be inferred here; state them, as in `let x: List<Int> = ...`")
    }
}

/** Each solved type parameter must fit its bounds, as `T : Entity` needs an Entity. */
private fun Checker.checkBounds(
    typeParameters: List<TypeParameter>,
    solved: Map<ParameterKey, TypeUse>,
    span: TextSpan,
) {
    for (parameter in typeParameters) {
        val actual = solved[parameter.key] ?: continue
        for (bound in parameter.bounds) {
            if (meets(actual, bound, solved)) continue
            val wanted = bound.applied(solved)
            val message =
                if (wanted == null || bound.named?.definition == Ordered.id) {
                    "${shown(actual)} values have no order"
                } else {
                    "`${parameter.name}` must be a ${shown(wanted)}, but here it is a ${shown(actual)}"
                }
            report(span, "formula_type_bound", message)
        }
    }
}

/**
 * The order a call checks its arguments in. A later one takes its type from the earlier ones, so `max(0, ratio)` and
 * `max(0, 2.5)` read their 0 as a Double.
 */
private enum class ArgumentRank {
    /** Its type does not depend on the slot. */
    Rigid,
    Flexible,
    Literal,
    IntegerLiteral,
    CollectionLiteral,
    Function,
}

private fun rank(
    argument: CallArgument,
    slot: TypeTemplate,
): ArgumentRank {
    if (argument !is CallArgument.Written) return ArgumentRank.Rigid
    if (slot is TypeTemplate.FunctionWrapper) return ArgumentRank.Function
    val written = argument.value
    val literal = (if (written is Unary) written.value else written) as? Literal
    return when {
        written is StringTemplate -> ArgumentRank.Literal
        literal != null -> if (literal.value is LiteralValue.Integer) ArgumentRank.IntegerLiteral else ArgumentRank.Literal
        written is ListLiteral || written is MapLiteral -> ArgumentRank.CollectionLiteral
        isFlexible(written) -> ArgumentRank.Flexible
        else -> ArgumentRank.Rigid
    }
}

private val TypeTemplate.parameter: ParameterKey? get() = (this as? TypeTemplate.ParameterWrapper)?.value

private fun Checker.argument(
    argument: CallArgument,
    slot: TypeTemplate,
    solved: MutableMap<ParameterKey, TypeUse>,
    scope: Scope,
): CheckedExpression {
    val wanted = slot.applied(solved)
    val node =
        when {
            argument is CallArgument.Given -> argument.node
            slot is TypeTemplate.FunctionWrapper -> functionArgument(argument as CallArgument.Written, slot, solved, scope)
            isFlexible((argument as CallArgument.Written).value) -> infer(argument.value, wanted, scope)
            else -> synthOnce(argument.value, scope)
        }
    if (wanted != null) {
        expect(node, wanted)
    } else if (!unify(slot, node.type, solved)) {
        report(argument.span, "formula_type_mismatch", "Expected ${shownTemplate(slot)}, found ${shown(node.type)}")
    }
    return node
}

/**
 * An argument where a function is wanted: its parameter types must be known, while its result may still be solved
 * from it. A parameter type the other arguments and the receiver left open comes from the lambda's own declaration,
 * as `pass { x: Int -> x + 1 }` solves `T` as Int.
 */
private fun Checker.functionArgument(
    argument: CallArgument.Written,
    slot: TypeTemplate.FunctionWrapper,
    solved: MutableMap<ParameterKey, TypeUse>,
    scope: Scope,
): CheckedExpression {
    val function = slot.value
    val lambda = argument.value as? Lambda
    function.parameters.forEachIndexed { index, parameter ->
        if (parameter.type.applied(solved) != null) return@forEachIndexed
        val declared = (lambda?.parameters?.getOrNull(index) as? NameBinding)?.type ?: return@forEachIndexed
        unify(parameter.type, lower(declared, scope), solved)
    }
    val parameters = function.parameters.map { it.name to (it.type.applied(solved) ?: return cannotInfer(argument)) }
    val context = function.context.map { it.name to (it.type.applied(solved) ?: return cannotInfer(argument)) }
    return infer(argument.value, functionUse(context, parameters, function.result.applied(solved) ?: ERROR), scope)
}

private fun Checker.cannotInfer(argument: CallArgument): CheckedExpression {
    report(argument.span, "formula_cannot_infer", "The type of this argument cannot be inferred here")
    return Invalid(ERROR, argument.span)
}

/** A context slot no argument fills: what is called like it here, as the key of a variable alone is, or the engine to ask. */
private fun Checker.fill(
    slot: FunctionParameterTemplate,
    state: CallState,
    call: CallSite,
): CheckedExpression? {
    val (span, scope) = call.span to call.scope
    val type = slot.type.applied(state.solved)
    if (type == null) {
        report(span, "formula_cannot_infer", "The type of `${slot.name}` cannot be inferred here")
        return null
    }
    if (type == ENGINE) return engineFor(slot, state.checked.filterNotNull(), span, scope)
    val name = call.name
    if (name != null) return keyHere(Name(slot.name, name.span), type, name, scope)
    report(span, "formula_context_unfillable", "This needs a ${shown(type)} as `${slot.name}`")
    return null
}

/**
 * Calls one of [functions] as [call]: every candidate is tried, and among those that fit, the most specific wins, then
 * the one that takes each written number and text at its own type. [operator] names the operator a call stands for, which a
 * failure then names.
 */
internal fun Checker.callFunctions(
    functions: List<FormulaFunction>,
    receiver: CheckedExpression?,
    call: CallSite,
    operator: String? = null,
): CheckedExpression {
    val (arguments, expected, span, scope, safe) = call
    val nullRead = receiver != null && receiver.type.isNullable && !safe
    val candidates = if (nullRead) functions.filter { it.takesNullReceiver } else functions
    val rigid = arguments.filterIsInstance<CallArgument.Written>().flatMap { rigidParts(it.value) }.map { synthOnce(it, scope) }
    val operands = listOfNotNull(receiver) + arguments.filterIsInstance<CallArgument.Given>().map { it.node } + rigid
    blocked(receiver, rigid, arguments, nullRead && candidates.isEmpty(), scope)?.let { return Invalid(ERROR, span, operands + it) }
    val receiverType = if (nullRead) receiver?.type else receiver?.type?.nonNull()
    val wanted = if (safe) expected?.nonNull() else expected
    val trials = candidates.map { it to attempt(it.callSignature, receiver, receiverType, call.copy(expected = wanted)) }
    val (function, trial) = choose(trials, arguments, operator, receiverType, span) ?: return Invalid(ERROR, span, operands)
    absorb(trial.trace)
    if (trial.trace.problems.isNotEmpty()) return Invalid(ERROR, span, operands + trial.written(span))
    trace.providers += function.name
    readsWith(function, span)
    val result = if (safe && receiver?.type?.isNullable == true) trial.result.orNull() else trial.result
    return askingLess(FunctionCall(function, trial.solved, trial.arguments, safe, result, span))
}

/**
 * Whether [this] takes any receiver, null included, because its receiver is an unbounded type parameter, as the
 * generic `interpolate` is, so `${maybe}` shows "null".
 */
private val FormulaFunction.takesNullReceiver: Boolean
    get() {
        val receiver = callSignature.slots.firstOrNull()?.type as? TypeTemplate.ParameterWrapper ?: return false
        return typeParameters.any { it.key == receiver.value && it.bounds.isEmpty() }
    }

/** The checked arguments a call at [span] wrote. One filled from scope stands at the call itself, where nobody wrote it. */
internal fun Trial.written(span: TextSpan): List<CheckedExpression> = arguments.filterNotNull().filter { it.span != span }

/**
 * Stops a call when its [receiver] or a [rigid] operand already failed, or when a nullable receiver is read without `?.`
 * by a call that cannot take null ([nullRead]); the call then adds no problem of its own. Gives the other arguments it
 * checked, or null when nothing stops the call.
 */
private fun Checker.blocked(
    receiver: CheckedExpression?,
    rigid: List<CheckedExpression>,
    arguments: List<CallArgument>,
    nullRead: Boolean,
    scope: Scope,
): List<CheckedExpression>? {
    if (receiver?.type == ERROR || rigid.any { it.type == ERROR }) {
        return arguments
            .filterIsInstance<CallArgument.Written>()
            .filter { isFlexible(it.value) && !isFunctionLike(it.value) }
            .map { infer(it.value, null, scope) }
    }
    if (receiver != null && nullRead) {
        readsNull(receiver)
        return emptyList()
    }
    return null
}

/** What of the argument [value] has the same type wherever it stands. Of a template that is what its holes show. */
private fun rigidParts(value: Expression): List<Expression> =
    when {
        value is StringTemplate -> value.parts.filterIsInstance<TemplatePart.Hole>().map { it.value }
        isFlexible(value) -> emptyList()
        else -> listOf(value)
    }

/**
 * Notes what [function] reads beside its arguments. A live value exists on an engine, while the realm runs changes, so
 * changes cannot read one.
 */
private fun Checker.readsWith(
    function: FormulaFunction,
    span: TextSpan,
) {
    if (function.reported) trace.reported = true
    if (function.live == null) return
    trace.live = true
    if (writable !=
        null
    ) {
        report(span, "formula_live_in_changes", "`${function.name}` is a live value, which changes to stored data cannot read")
    }
}

/** The candidate that came closest explains why none fits, and one that knows whose value it reads does before the others. */
private val NEAREST: Comparator<Trial> = compareBy({ !it.receiverFits }, { it.trace.problems.size }, { !it.knowsWhose })

/** Whether what fills its context has a name here, although it may not be there. */
private val Trial.knowsWhose: Boolean
    get() = trace.names.any { it.key != null && (it.binding != null || it.meaning is NameMeaning.Output) }

/** The candidate a call keeps, or null when the call failed and its problem is reported. */
private fun Checker.choose(
    trials: List<Pair<FormulaFunction, Trial>>,
    arguments: List<CallArgument>,
    operator: String?,
    receiverType: TypeUse?,
    span: TextSpan,
): Pair<FormulaFunction, Trial>? {
    val applicable =
        trials.filter {
            it.second.trace.problems
                .isEmpty()
        }
    if (applicable.size == 1 || (applicable.isEmpty() && trials.size == 1)) return (applicable.ifEmpty { trials }).single()
    if (applicable.size > 1) {
        val equals = mostSpecific(applicable, isDotted = receiverType != null)
        return equals.singleOrNull() ?: literalMatch(equals, arguments) ?: run {
            absorb(applicable.first().second.trace)
            report(span, "formula_ambiguous_function", "Several `${trials.first().first.name}` fit here equally well")
            null
        }
    }
    // For an operator, a plain argument mismatch reads better as the operator not applying to its operands.
    val best = trials.minWithOrNull(compareBy(NEAREST) { it.second }) ?: return null
    val problems = best.second.trace.problems
    if (operator == null || (best.second.receiverFits && problems.any { it.code != "formula_type_mismatch" })) return best
    problems.clear()
    absorb(best.second.trace)
    val operands =
        (
            listOfNotNull(receiverType) +
                best.second.arguments
                    .drop(1)
                    .mapNotNull { it?.type }
        ).joinToString(" and ") { shown(it) }
    report(span, "formula_type_mismatch", "`$operator` does not apply to $operands")
    return null
}

/**
 * The candidate that takes every number and text written in [arguments] at the type it has on its own, when exactly one
 * does, so `10.seconds / 3` divides by an Int although a Long and a Double fit too. A text that no candidate takes as
 * text decides nothing.
 */
private fun literalMatch(
    candidates: List<Pair<FormulaFunction, Trial>>,
    arguments: List<CallArgument>,
): Pair<FormulaFunction, Trial>? {
    val literals =
        arguments.filterIsInstance<CallArgument.Written>().mapNotNull { written ->
            written.value.writtenType()?.let { written.value.span to it }
        }
    val deciding = literals.filter { (span, type) -> type != TEXT || candidates.any { it.second.takes(span, type) } }
    return candidates.singleOrNull { (_, trial) -> deciding.all { (span, type) -> trial.takes(span, type) } }
}

/** Whether the argument written at [span] became a [type] here. */
private fun Trial.takes(
    span: TextSpan,
    type: TypeUse,
): Boolean = arguments.any { it != null && it.span == span && it.type == type }

/** Calls the function value [callee] of [type] as [call], its first argument [receiver] when a dot wrote it. */
internal fun Checker.invoke(
    callee: CheckedExpression,
    type: FunctionTypeUse,
    call: CallSite,
    receiver: CheckedExpression? = null,
): CheckedExpression {
    val (span, safe) = call.span to call.safe
    val signature = if (receiver == null) type.callSignature else type.callSignature.afterDot()
    val expected = if (safe) call.expected?.nonNull() else call.expected
    val trial = attempt(signature, receiver, receiver?.type?.nonNull(), call.copy(expected = expected))
    absorb(trial.trace)
    if (trial.trace.problems.isNotEmpty()) return Invalid(ERROR, span, listOfNotNull(callee, receiver) + trial.written(span))
    val throughNull = safe && receiver?.type?.isNullable != false
    val result = if (throughNull) type.result.orNull() else type.result
    return Invoke(callee, trial.arguments.map { it ?: Invalid(ERROR, span) }, safe, result, span, isDotted = receiver != null)
}

/** This signature as a call whose first argument stands before a dot. */
private fun Signature.afterDot(): Signature = Signature(slots.take(1), slots.drop(1), result, defaulted, typeParameters)

/** A formula function as a function value of the [expected] function type, when one of [functions] fits it. */
internal fun Checker.functionValue(
    name: Name,
    functions: List<FormulaFunction>,
    expected: FunctionTypeUse,
): CheckedExpression {
    val wanted = expected.context + expected.parameters
    val fitting =
        functions.mapNotNull { function ->
            val slots = function.signature.context + function.signature.parameters
            val solved = mutableMapOf<ParameterKey, TypeUse>()
            val fits = slots.size == wanted.size && slots.zip(wanted).all { (slot, parameter) -> unify(slot.type, parameter.type, solved) }
            if (fits && unify(function.signature.result, expected.result, solved)) function to solved else null
        }
    if (fitting.size != 1) {
        if (fitting.isEmpty()) {
            report(name.span, "formula_type_mismatch", "`${name.text}` is not a ${shown(TypeUse.FunctionWrapper(expected))}")
        } else {
            report(name.span, "formula_ambiguous_function", "Several `${name.text}` fit here equally well")
        }
        return Invalid(ERROR, name.span)
    }
    val (function, solved) = fitting.single()
    val result = function.signature.result.applied(solved) ?: return Invalid(ERROR, name.span).also { cannotInferAt(name.span) }
    checkBounds(function.typeParameters, solved, name.span)
    trace.providers += function.name
    readsWith(function, name.span)
    val type = TypeUse.createFunction(context = expected.context, parameters = expected.parameters, result = result)
    return FunctionReference(function, solved, type, name.span)
}

internal fun Checker.cannotInferAt(span: TextSpan) {
    report(span, "formula_cannot_infer", "The type here cannot be inferred; state it")
}

/** Expressions whose type depends on where they stand, so a call checks them again for each candidate. */
internal fun isFlexible(expression: Expression): Boolean =
    when (expression) {
        is Literal, is Name, is Member, is Lambda, is Shorthand, is ListLiteral, is MapLiteral, is StringTemplate -> true
        is Unary -> expression.value is Literal
        is Call -> expression.arguments.isEmpty() && expression.trailing == null
        else -> false
    }

private fun isFunctionLike(expression: Expression): Boolean = expression is Lambda || expression is Shorthand
