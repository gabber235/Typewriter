package com.typewritermc.formula.check

import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.formulaForm
import com.typewritermc.formula.syntax.Argument
import com.typewritermc.formula.syntax.Call
import com.typewritermc.formula.syntax.Expression
import com.typewritermc.formula.syntax.Index
import com.typewritermc.formula.syntax.Literal
import com.typewritermc.formula.syntax.LiteralValue
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.formula.syntax.StringTemplate
import com.typewritermc.formula.syntax.TemplatePart
import com.typewritermc.formula.syntax.Unary
import com.typewritermc.formula.syntax.UnaryOperator
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.floatScalar
import com.typewritermc.types.function
import com.typewritermc.types.named
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FloatWidth
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeTemplate
import skirout.editor.v1.type_catalog.TypeUse
import java.math.BigDecimal
import com.typewritermc.formula.syntax.ListLiteral as ListNode
import com.typewritermc.formula.syntax.MapLiteral as MapNode

// Literals, names, calls, collections and string templates.

internal fun Checker.literal(
    value: LiteralValue,
    span: TextSpan,
    expected: TypeUse?,
    negative: Boolean,
): CheckedExpression {
    val scalar = (expected?.nonNull() as? TypeUse.ScalarWrapper)?.value
    return when (value) {
        is LiteralValue.Integer -> number(BigDecimal.valueOf(value.value).signed(negative), scalar, span, whole = true)
        is LiteralValue.Decimal -> number(value.value.signed(negative), scalar, span, whole = false)
        is LiteralValue.Text -> Constant(value.value, TEXT, span)
        is LiteralValue.Bool -> Constant(value.value, BOOLEAN, span)
        LiteralValue.Null -> Constant(null, if (expected?.isNullable == true) expected else NULL, span)
    }
}

private fun BigDecimal.signed(negative: Boolean): BigDecimal = if (negative) negate() else this

/**
 * A number literal takes the expected numeric type; otherwise a whole number is an Int, or a Long when it must be.
 * Its value is the form a stored value of that type has: an exact Int or Long, the nearest Float or Double, or the
 * Decimal in its one evaluation form.
 */
private fun Checker.number(
    value: BigDecimal,
    expected: ScalarKind?,
    span: TextSpan,
    whole: Boolean,
): CheckedExpression {
    val kind = numberKind(value, expected, whole)
    val constant: Any? =
        when (kind) {
            is ScalarKind.IntegerWrapper -> {
                runCatching {
                    if (kind.use ==
                        INT
                    ) {
                        value.intValueExact()
                    } else {
                        value.longValueExact()
                    }
                }.getOrNull()
            }

            is ScalarKind.FloatWrapper -> {
                if (kind.value.width == FloatWidth.THIRTY_TWO) {
                    value.toFloat().takeIf(Float::isFinite)
                } else {
                    value.toDouble().takeIf(Double::isFinite)
                }
            }

            else -> {
                value.formulaForm()
            }
        }
    if (constant == null) {
        report(span, "formula_number_out_of_range", "$value does not fit ${shown(kind.use)}")
        return Invalid(ERROR, span)
    }
    return Constant(constant, kind.use, span)
}

/** The type this number literal has where nothing is expected of it, or null for any other expression. */
internal fun Expression.literalNumberType(): TypeUse? {
    val negative = this is Unary && operator == UnaryOperator.Negate
    return when (val value = ((if (negative) (this as Unary).value else this) as? Literal)?.value) {
        is LiteralValue.Integer -> numberKind(BigDecimal.valueOf(value.value).signed(negative), null, whole = true).use
        is LiteralValue.Decimal -> numberKind(value.value, null, whole = false).use
        else -> null
    }
}

/** The type a written text, template or number has where nothing is expected of it, or null for any other expression. */
internal fun Expression.writtenType(): TypeUse? {
    val text = this is StringTemplate || (this as? Literal)?.value is LiteralValue.Text
    return if (text) TEXT else literalNumberType()
}

private fun numberKind(
    value: BigDecimal,
    expected: ScalarKind?,
    whole: Boolean,
): ScalarKind =
    when {
        expected is ScalarKind.IntegerWrapper && whole -> expected
        expected is ScalarKind.FloatWrapper || expected == ScalarKind.DECIMAL -> expected
        !whole -> floatScalar(FloatWidth.SIXTY_FOUR)
        runCatching { value.intValueExact() }.isSuccess -> (INT as TypeUse.ScalarWrapper).value
        else -> (LONG as TypeUse.ScalarWrapper).value
    }

/** A name: a value, read or called by what is expected; a case; a function, called or as a value; or a type. */
internal fun Checker.name(
    name: Name,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val wantedFunction = expected?.nonNull()?.function
    return when (val named = lookup(name, expected, scope)) {
        is Named.Value -> {
            val function = named.node.type.function
            if (function != null &&
                wantedFunction == null
            ) {
                invoke(named.node, function, CallSite(emptyList(), expected, name.span, scope, name = name))
            } else {
                named.node
            }
        }

        is Named.Case -> {
            construct(named.type, emptyList(), name.span, scope)
        }

        is Named.Functions -> {
            if (wantedFunction != null) {
                functionValue(name, named.functions, wantedFunction)
            } else {
                callFunctions(named.functions, null, CallSite(emptyList(), expected, name.span, scope, name = name))
            }
        }

        is Named.Type -> {
            Constant(named.type, TYPE_VALUE, name.span)
        }

        Named.Nothing -> {
            Invalid(ERROR, name.span)
        }
    }
}

internal fun written(argument: Argument): CallArgument = CallArgument.Written(argument.name, argument.value, argument.span)

internal fun written(expression: Expression): CallArgument = CallArgument.Written(null, expression, expression.span)

internal fun Checker.call(
    call: Call,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val arguments = call.arguments.map(::written) + listOfNotNull(call.trailing?.let(::written))
    return when (val callee = call.callee) {
        is Name -> {
            callName(callee, arguments, expected, call.span, scope)
        }

        is Member -> {
            behindBook(callee, scope, expected)?.let { callName(it, arguments, expected, call.span, scope) }
                ?: callMember(callee, arguments, expected, call.span, scope)
        }

        else -> {
            invokeValue(synthOnce(callee, scope), CallSite(arguments, expected, call.span, scope))
        }
    }
}

private fun Checker.callName(
    callee: Name,
    arguments: List<CallArgument>,
    expected: TypeUse?,
    span: TextSpan,
    scope: Scope,
): CheckedExpression {
    caret?.reach(callee, expected) { CaretPlace.Value(scope) }
    keyedCall(callee, CallSite(arguments, expected, span, scope, name = callee))?.let { return it }
    val looked = lookup(callee, null, scope)
    val named = if (looked is Named.Nothing && callee.book == null) caseCallee(callee, expected) ?: looked else looked
    return when (named) {
        is Named.Value -> invokeValue(named.node, CallSite(arguments, expected, span, scope, name = callee))
        is Named.Case -> construct(named.type, arguments, span, scope)
        is Named.Type -> construct(named.type, arguments, span, scope)
        is Named.Functions -> callFunctions(named.functions, null, CallSite(arguments, expected, span, scope, name = callee))
        Named.Nothing -> construct(ERROR, arguments, span, scope)
    }
}

private fun Checker.callMember(
    callee: Member,
    arguments: List<CallArgument>,
    expected: TypeUse?,
    span: TextSpan,
    scope: Scope,
): CheckedExpression {
    qualifiedType(callee, scope)?.let { return construct(it, arguments, span, scope) }
    val target = synthOnce(callee.target, scope)
    caret?.reach(callee.name, expected) { CaretPlace.Member(target, callee.safe, scope) }
    if (target.type == ERROR) return construct(ERROR, arguments, span, scope)
    val site = CallSite(arguments, expected, span, scope, callee.safe, callee.name)
    boundKeyedRead(target, callee.name, site)?.let { return it }
    val field = fieldType(target.type.nonNull(), callee.name.text, callee.name.span)
    val read =
        if (field != null) {
            if (target.type.isNullable && !callee.safe) {
                readsNull(target)
                return construct(ERROR, arguments, span, scope)
            }
            FieldRead(target, callee.name.text, callee.safe, field, callee.span)
        } else {
            (target as? ResourceRead)?.let { entry -> outputMember(entry.id, callee.name) }
                ?: return offeredKeyedRead(target, callee.name, environment.functions(callee.name.text), span, arguments)
                    ?: callNamed(callee.name.text, target, site, callee.name)
        }
    return invokeValue(read, site)
}

/** A case name the lookup did not know because a callee has no expected type of its own: the expected union's case. */
private fun Checker.caseCallee(
    callee: Name,
    expected: TypeUse?,
): Named? {
    val case = caseNamed(callee.text, expected) ?: return null
    trace.problems.removeAll { it.span == callee.span }
    trace.names.removeAll { it.span == callee.span }
    answer(callee, NameMeaning.Case, environment.inScope(callee.text))
    return Named.Case(case)
}

private fun Checker.invokeValue(
    callee: CheckedExpression,
    call: CallSite,
): CheckedExpression {
    val (arguments, _, span, scope, safe) = call
    if (callee.type == ERROR) return construct(ERROR, arguments, span, scope)
    val function = callee.type.nonNull().function
    if (function == null) {
        report(callee.span, "formula_not_callable", "This is a ${shown(callee.type)}, not a function")
        return construct(ERROR, arguments, span, scope)
    }
    if (callee.type.isNullable && !safe) {
        readsNull(callee)
        return construct(ERROR, arguments, span, scope)
    }
    return invoke(callee, function, call)
}

/**
 * Calls the functions named [name] as [call], with [receiver] as their first context slot; [member] is the member
 * the call was written as, and [operator] the operator it stands for.
 */
internal fun Checker.callNamed(
    name: String,
    receiver: CheckedExpression,
    call: CallSite,
    member: Name? = null,
    operator: String? = null,
): CheckedExpression {
    val (arguments, _, span, scope) = call
    val functions = environment.functions(name)
    if (functions.isNotEmpty() ||
        receiver.type == ERROR
    ) {
        return callFunctions(functions, receiver, call, operator)
    }
    if (member != null) {
        report(member.span, "formula_unknown_member", "${shown(recordBehind(receiver.type.nonNull()))} has no member `$name`")
    } else {
        report(span, "formula_type_mismatch", "`${operator ?: name}` does not apply to ${shown(receiver.type)}")
    }
    val checked = arguments.filterIsInstance<CallArgument.Written>().map { infer(it.value, null, scope) }
    return Invalid(ERROR, span, if (member == null) listOf(receiver) + checked else checked)
}

internal fun Checker.index(
    index: Index,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression = callNamed("get", synthOnce(index.target, scope), CallSite(listOf(written(index.index)), expected, index.span, scope))

internal fun Checker.list(
    node: ListNode,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val wanted = expected?.nonNull()?.named?.takeIf { it.definition == StandardTypes.list || it.definition == StandardTypes.set }
    val item = wanted?.arguments?.singleOrNull()
    val items = node.items.map { infer(it, item, scope).also { checked -> if (item != null) expect(checked, item) } }
    val type =
        item ?: joinAll(items.map { it.type }) ?: run {
            cannotInferAt(node.span)
            return Invalid(ERROR, node.span)
        }
    return ListOf(items, (wanted?.definition ?: StandardTypes.list).use(listOf(type)), node.span)
}

internal fun Checker.map(
    node: MapNode,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    val wanted = expected?.nonNull()?.named?.takeIf { it.definition == StandardTypes.map }
    val key = wanted?.arguments?.getOrNull(0)
    val value = wanted?.arguments?.getOrNull(1)
    val entries = node.entries.map { (k, v) -> checked(k, key, scope) to checked(v, value, scope) }
    val keyType = key ?: joinAll(entries.map { it.first.type })
    val valueType = value ?: joinAll(entries.map { it.second.type })
    if (keyType == null || valueType == null) {
        cannotInferAt(node.span)
        return Invalid(ERROR, node.span)
    }
    return MapOf(entries, StandardTypes.map.use(listOf(keyType, valueType)), node.span)
}

private fun Checker.checked(
    expression: Expression,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression = infer(expression, expected, scope).also { if (expected != null) expect(it, expected) }

/** The type every one of [types] fits, the error type when they disagree, or null when there are none. */
private fun Checker.joinAll(types: List<TypeUse>): TypeUse? = types.reduceOrNull { a, b -> join(a, b) ?: ERROR }

/** The `template` that makes a [wanted] and the type of its parts, or null when no string template makes one. */
private fun Checker.templateOf(wanted: TypeUse): Pair<FormulaFunction, TypeUse>? {
    val results = environment.functions("template").map { it to it.signature.result.applied(emptyMap()) }
    val making = results.filter { (_, result) -> result != null && fits(result, wanted) }
    // Where text fits as it is, no other type makes something else of it.
    val function = (making.firstOrNull { (_, result) -> result == TEXT } ?: making.firstOrNull())?.first ?: return null
    val parameter = function.signature.parameters.singleOrNull() ?: return null
    val parts = parameter.type as? TypeTemplate.NamedWrapper ?: return null
    val argument = parts.value.arguments.singleOrNull() ?: return null
    val part = argument.applied(emptyMap()) ?: return null
    return function to part
}

/** A text without holes where a string template makes the [expected] type, or null where it is only text. */
internal fun Checker.writtenText(
    node: Literal,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression? {
    val text = node.value as? LiteralValue.Text ?: return null
    val wanted = expected?.nonNull()?.takeUnless { it == ERROR || fits(TEXT, it) } ?: return null
    if (templateOf(wanted) == null) return null
    return template(StringTemplate(listOf(TemplatePart.Text(text.value, node.span)), node.span), expected, scope)
}

/**
 * `"a${x}b"` is `template(["a", x.interpolate(), "b"])`, with the `template` the expected type picks. Where its parts
 * are not text, the text the creator wrote enters as `"a".markup()`, so the template can tell it from a value.
 */
internal fun Checker.template(
    node: StringTemplate,
    expected: TypeUse?,
    scope: Scope,
): CheckedExpression {
    // Where no template makes the expected type this is text, and whoever expected the type reports the mismatch.
    val wanted = expected?.nonNull()?.takeUnless { it == ERROR || fits(TEXT, it) || templateOf(it) == null } ?: TEXT
    val template = templateOf(wanted)
    if (template == null) {
        report(node.span, "formula_type_mismatch", "No string template makes a ${shown(wanted)}")
        return Invalid(ERROR, node.span, node.parts.filterIsInstance<TemplatePart.Hole>().map { synthOnce(it.value, scope) })
    }
    val (function, partType) = template
    val parts =
        node.parts.map { part ->
            when (part) {
                is TemplatePart.Text -> {
                    val text = Constant(part.text, TEXT, part.span)
                    if (partType == TEXT) text else intoPart("markup", text, partType, scope)
                }

                is TemplatePart.Hole -> {
                    hole(part, partType, scope)
                }
            }
        }
    if (parts.any { it.type == ERROR }) return Invalid(ERROR, node.span, parts)
    trace.providers += function.name
    return FunctionCall(
        function,
        emptyMap(),
        listOf(ListOf(parts, StandardTypes.list.use(listOf(partType)), node.span)),
        false,
        wanted,
        node.span,
    )
}

/**
 * `${value}` is `value.interpolate()`, and `${value:format}` is `value.format("format").interpolate()`. A value whose
 * type has no `interpolate` for this template enters as the creator text every value has.
 */
private fun Checker.hole(
    hole: TemplatePart.Hole,
    partType: TypeUse,
    scope: Scope,
): CheckedExpression {
    var value = synthOnce(hole.value, scope)
    val format = hole.format
    if (format != null && value.type != ERROR) {
        value = callNamed("format", value, CallSite(listOf(CallArgument.Given(Constant(format, TEXT, hole.span))), null, hole.span, scope))
    }
    if (value.type == ERROR) return Invalid(ERROR, hole.span, listOf(value))
    val type = value.type.nonNull()
    val ownPart =
        when {
            partType == TEXT -> {
                true
            }

            type == TEXT -> {
                false
            }

            else -> {
                partFunctions("interpolate", partType).any { function ->
                    val receiver = function.signature.context.first()
                    unify(receiver.type, type, mutableMapOf())
                }
            }
        }
    if (ownPart) return intoPart("interpolate", value, partType, scope)
    return intoPart("interpolate", intoPart("interpolate", value, TEXT, scope), partType, scope)
}

/** Every function [name] that turns a value into a [part]. */
private fun Checker.partFunctions(
    name: String,
    part: TypeUse,
): List<FormulaFunction> =
    environment.functions(name).filter { function ->
        function.signature.context.isNotEmpty() &&
            function.signature.result
                .applied(emptyMap())
                ?.let { fits(it, part) } == true
    }

/** [value] as a [part] of a template, through the function [name] that makes one. */
private fun Checker.intoPart(
    name: String,
    value: CheckedExpression,
    part: TypeUse,
    scope: Scope,
): CheckedExpression {
    if (value.type == ERROR) return value
    val functions = partFunctions(name, part)
    if (functions.isEmpty()) {
        report(value.span, "formula_type_mismatch", "`$name` makes no ${shown(part)} of ${shown(value.type)}")
        return Invalid(ERROR, value.span, listOf(value))
    }
    val made = callFunctions(functions, value, CallSite(emptyList(), part, value.span, scope))
    return if (made is FunctionCall) made.copy(implicit = true) else made
}
