package com.typewritermc.formula.check

import com.typewritermc.events.KEPT_VALUE
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.stdlib.CollectionFormulasGeneratedFormulaProvider
import com.typewritermc.formula.syntax.Member
import com.typewritermc.formula.syntax.Name
import com.typewritermc.identity.IdentityDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.StandardTypes
import com.typewritermc.types.isUnit
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse

// `party.all` lists everything a variable keeps. Each row gives its keys by name and what is kept for them as `value`, and
// a row of a variable with fields is the thing itself. A filter that says what a key or the value equals reads only those
// rows. Any other reads them all.

/** What a creator writes after the name of a variable for every row of it. */
internal const val ALL: String = "all"

/** Every stored row of [variable]. With [keys], by their names, or a [value], only the rows that have exactly those. */
data class EveryRow(
    val variable: ResourceId,
    override val type: TypeUse,
    override val span: TextSpan,
    val keys: Map<String, CheckedExpression> = emptyMap(),
    val value: CheckedExpression? = null,
) : CheckedExpression {
    override val parts: List<CheckedExpression> get() = keys.values + listOfNotNull(value)
}

/** `party.all` or `Gate.all`, or null when [member] is anything else. */
internal fun Checker.everyRow(
    member: Member,
    scope: Scope,
): CheckedExpression? {
    if (member.name.text != ALL) return null
    val variable = asName(member.target, scope)?.takeIf { it.book != null || scope.find(it.text) == null } ?: return null
    val id = referenceAt[variable.span]?.takeIf { it.output == null }?.target ?: return null
    val value = environment.reference(id) ?: return null
    if (value.isBook) return everyUse(id, value, variable, member.span)
    val row = value.row ?: return null
    answer(variable, NameMeaning.Resource(id), emptyList())
    trace.stored = true
    return EveryRow(id, StandardTypes.list.use(listOf(normalize(row))), member.span)
}

/**
 * [call], which asks only for the rows it can keep when it is a filter of every row. It still filters them, so what cannot
 * be asked for never changes what it gives.
 */
internal fun Checker.askingLess(call: FunctionCall): FunctionCall {
    val rows = call.arguments.firstOrNull() as? EveryRow ?: return call
    val filter = call.arguments.getOrNull(1) as? Lambda
    val row = (filter?.parameters?.singleOrNull() as? CheckedBinding.Named)?.name
    // An extension can call a function of its own `filter` too, which may keep other rows.
    if (call.function.typeParameters != KEEPS.typeParameters || row == null) return call
    val conditions = filter.body.split(true)
    val told = knownWhen(filter.body).keys
    val tested = conditions.filterIsInstance<TypeTest>().mapNotNullTo(hashSetOf()) { partOf(it.value) }
    val asked =
        conditions
            .filterIsInstance<Equals>()
            .filterNot { it.negated }
            .mapNotNull { asked(it.left, it.right, row, rows) ?: asked(it.right, it.left, row, rows) }
            // The rows are asked for before the filter runs. A null finds none of them, but nothing else may rest on what
            // the filter finds out first.
            .filterNot { (_, other) -> partOf(other) in tested || other.restsOn(told, ::partOf) }
            .toMap()
    val fewer = rows.copy(keys = asked.filterKeys { it != KEPT_VALUE }, value = asked[KEPT_VALUE])
    return call.copy(arguments = listOf(fewer) + call.arguments.drop(1))
}

/** The key or value of [row] that [part] reads, with the [other] side when that is the same for every one of the [rows]. */
private fun Checker.asked(
    part: CheckedExpression,
    other: CheckedExpression,
    row: String,
    rows: EveryRow,
): Pair<String, CheckedExpression>? {
    val name = part.partOf(row) ?: return null
    val variable = environment.reference(rows.variable) ?: return null
    val type = normalize((variable.context[name] ?: variable.type).nonNull())
    val exact = name in variable.context || (name == KEPT_VALUE && isExact(type))
    return (name to other).takeIf { exact && other.staysSame(row) && fits(other.type.nonNull(), type) }
}

/** The name of what this reads of the one [row], or null when it reads anything else. A field of a thing is stored inside it. */
private fun CheckedExpression.partOf(row: String): String? =
    when (this) {
        is FieldRead -> field.takeIf { target.isLocal(row) }
        is ThingRead -> name.takeIf { isKey && target.isLocal(row) }
        else -> null
    }

private fun CheckedExpression.isLocal(name: String): Boolean = this is LocalRead && this.name == name

/** Whether this reads something of a part that was [told] about, or is worked out from one. */
private fun CheckedExpression.restsOn(
    told: Set<ReadPart>,
    partOf: (CheckedExpression) -> ReadPart?,
): Boolean = parts.any { partOf(it) in told || it.restsOn(told, partOf) }

/** Whether this only reads something, and nothing of [row]. */
private fun CheckedExpression.staysSame(row: String): Boolean =
    when (this) {
        is LocalRead -> name != row
        is Constant -> value != null
        is Construct, is KeyLiteral, is ResourceRead, is FieldRead, is ThingRead -> parts.all { it.staysSame(row) }
        else -> false
    }

/** Whether two values of [type] are equal exactly when they are stored alike, which one with a fraction is not. */
private fun Checker.isExact(type: TypeUse): Boolean {
    val shape = schema(type)?.representation
    return environment.thingOf(type) != null ||
        environment.bookOfUse(type) != null ||
        ancestors(type).any { it.definition == IdentityDefinition.id } ||
        (shape as? ResolvedRepresentation.ScalarWrapper)?.value?.kind.let { it is ScalarKind.IntegerWrapper || it in EXACT } ||
        closedCasesOf(type)?.all { schema(it)?.representation?.isUnit == true } == true
}

private val EXACT = setOf(ScalarKind.TEXT, ScalarKind.BOOLEAN)

/** The standard function that keeps the items of a list a condition holds for. Its type parameter is of no other function. */
private val KEEPS: FormulaFunction =
    CollectionFormulasGeneratedFormulaProvider().functions.single { it.name == "filter" && it.typeParameters.isNotEmpty() }
