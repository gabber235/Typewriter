package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.syntax.Name
import com.typewritermc.identity.IdDefinition
import com.typewritermc.types.ResourceId
import com.typewritermc.types.toTemplate
import com.typewritermc.types.use
import skirout.editor.v1.type_catalog.FunctionParameterTemplate
import skirout.editor.v1.type_catalog.TypeUse

// A variable with an `Id` among its keys has nothing until somebody makes one. A call of it does, as in
// `Party(title = "Red")`, and Typewriter fills in the `Id`. Without an `Id` the same keys always mean the same one, so a
// call only says which.

private val ID = IdDefinition.id.use()

/** Makes a new thing of [variable] with these [keys] and [fields]. With [safe], a null key makes nothing and gives null. */
internal data class Make(
    val variable: ResourceId,
    val keys: Map<String, CheckedExpression>,
    val fields: Map<String, CheckedExpression>,
    val safe: Boolean,
    override val type: TypeUse,
    override val span: TextSpan,
) : CheckedExpression {
    override val parts: List<CheckedExpression> get() = keys.values + fields.values
}

/** The key Typewriter fills in when one is made, or null when the keys alone say which one it is. */
internal val ReferencedValue.madeBy: String? get() = context.entries.firstOrNull { (_, type) -> type == ID }?.key

/** The keys that somebody gives. */
internal val ReferencedValue.givenKeys: Map<String, TypeUse> get() = context.filterValues { it != ID }

/** Whether a thing of [type] never comes back once it is dropped. */
internal fun Checker.endsForGood(type: TypeUse): Boolean =
    environment.thingOf(type.nonNull())?.let { environment.reference(it) }?.madeBy != null

/**
 * Makes one of [id] as [call] says, the first key given by [receiver] when a dot wrote it. Every key is written and none is
 * taken from where this runs, so the line shows what is made and for whom.
 */
internal fun Checker.making(
    id: ResourceId,
    value: ReferencedValue,
    receiver: CheckedExpression?,
    call: CallSite,
): CheckedExpression {
    val name = call.name?.text.orEmpty()
    if (writable == null) {
        report(call.span, "formula_make_outside_changes", "`$name(...)` makes a new one, which only changes can do")
        return Invalid(ERROR, call.span)
    }
    call.arguments.firstOrNull { it.name?.text == value.madeBy }?.let {
        report(it.span, "formula_id_given", "Typewriter fills in `${value.madeBy}`, so nobody gives it")
        return Invalid(ERROR, call.span)
    }
    val keys = value.givenKeys.slots()
    val fields = value.fields.orEmpty().slots()
    val before = if (receiver == null) 0 else 1
    val type = normalize(value.type)
    val trial =
        attempt(
            Signature(keys.take(before), keys.drop(before) + fields, type.toTemplate(), fields.mapTo(hashSetOf()) { it.name }),
            receiver,
            receiver?.type?.nonNull(),
            call.copy(expected = null),
        )
    absorb(trial.trace)
    if (trial.trace.problems.isNotEmpty()) return Invalid(ERROR, call.span, listOfNotNull(receiver) + trial.written(call.span))
    val (given, set) = trial.arguments.take(keys.size) to trial.arguments.drop(keys.size)
    val throughNull = call.safe && receiver?.type?.isNullable == true
    return Make(
        id,
        keys.map { it.name }.zip(given.map { checkNotNull(it) }).toMap(),
        buildMap { fields.zip(set).forEach { (field, node) -> node?.let { put(field.name, it) } } },
        throughNull,
        if (throughNull) type.orNull() else type,
        call.span,
    )
}

context(checker: Checker)
private fun Map<String, TypeUse>.slots(): List<FunctionParameterTemplate> =
    map { (name, type) -> FunctionParameterTemplate(name = name, type = checker.normalize(type).toTemplate()) }

/** Reports that [name] alone names a variable of which there can be many, and nothing says which one. */
internal fun Checker.madeUnnamed(name: Name): CheckedExpression {
    val text = name.text
    report(name.span, "formula_made_unnamed", "This does not say which `$text`. Calling it makes a new one, as in `$text(...)`")
    return Invalid(ERROR, name.span)
}
