package com.typewritermc.formula.check

import com.typewritermc.formula.syntax.Name
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.FunctionParameterUse
import skirout.editor.v1.type_catalog.TypeUse

// The outputs of the entries a chain passed. A checked formula reads one through a context slot of its own, so it is
// kept, passed on and captured as every other value of where the formula runs, and only when a formula reads it.

private const val OUTPUT_SLOT = "output:"

/** What [producer] gives a chain as [output]. */
data class OutputName(
    val producer: ResourceId,
    val output: String,
) {
    /** The context slot this is read through. No parameter has such a name, since no Kotlin name holds a colon. */
    val slot: String get() = "$OUTPUT_SLOT${output.length}:$output:${producer.value}"

    companion object {
        /** The output the context slot [slot] holds, or null when it is a parameter the formula's position declares. */
        fun of(slot: String): OutputName? {
            if (!slot.startsWith(OUTPUT_SLOT)) return null
            val length = slot.substring(OUTPUT_SLOT.length).substringBefore(':')
            val start = OUTPUT_SLOT.length + length.length + 1
            val end = start + length.toInt()
            return OutputName(ResourceId(slot.substring(end + 1)), slot.substring(start, end))
        }
    }
}

/**
 * What changes of the entries [by] did to something the chain carries: they dropped it on every way to here when it is
 * [certain], and otherwise only on some. Something that starts again after a drop is still there.
 */
data class OutputLoss(
    val by: Set<ResourceId>,
    val certain: Boolean,
)

/**
 * An output a formula can read where it runs. Reading one that does not [always] come along is a problem. Links of one
 * entry can give it under one name with [others] than [type]. No formula can then read it, since it has no one type.
 */
data class FormulaOutput(
    val name: OutputName,
    val type: TypeUse,
    val always: Boolean,
    val others: List<TypeUse> = emptyList(),
    /** What a formula writes for it. For the input of an entry this changes with a rename, and [name] does not. */
    val called: String = name.output,
    /** Whether it is what a link filled in for its entry, and not what the entry gave. */
    val isInput: Boolean = false,
    /** Whether a later input has its name, so that a formula reads it only as a member of its entry. */
    val isCovered: Boolean = false,
    /** Whether it is a `let` of the changes of its entry. Its [type] is then only known by [FormulaEnvironment.keptType]. */
    val isKept: Boolean = false,
    val loss: OutputLoss? = null,
) {
    /** Whether a creator chose its name. Its fields are then read through that name alone. */
    val isNamed: Boolean get() = isInput || isKept

    val isConflicting: Boolean get() = others.isNotEmpty()

    /** Whether reading it here is no problem. */
    val isReadable: Boolean get() = always && !isConflicting

    val slot: FunctionParameterUse get() = FunctionParameterUse(name = name.slot, type = type)
}

/** Whether this slot holds an output that may be empty, or the engine of one, which then reads as null. */
val FunctionParameterUse.mayBeAbsent: Boolean get() = !isDeclared && type.isNullable

/** Whether the position of the formula declares this slot, unlike that of an output or an engine. */
val FunctionParameterUse.isDeclared: Boolean get() = OutputName.of(name) == null && EngineSlot.of(name) == null

/**
 * The outputs [name] can mean where no stored reference says which: those called that, and with [fields] also, when there
 * are none, those with a field called that. The fields of an input or a `let` are read through its name alone, so one a
 * creator adds never gives another name a second meaning.
 */
internal fun Checker.outputsNamed(
    name: String,
    fields: Boolean = false,
): List<OutputName> {
    val open = outputs.filterNot { it.isCovered }
    val called = open.filter { it.called == name }
    if (called.isNotEmpty() || !fields) return called.map { it.name }
    return open.filter { !it.isNamed && hasField(it, name) }.map { it.name }
}

private fun Checker.hasField(
    output: FormulaOutput,
    name: String,
): Boolean = !output.isConflicting && schema(recordBehind(normalize(output.type.nonNull())))?.fields.orEmpty().any { it.key == name }

/** The type [name] reads of [output] in [scope], which is called that or has a field that is. */
internal fun Checker.typeOf(
    output: OutputName,
    name: Name,
    scope: Scope,
): TypeUse {
    val given = typed(outputs.first { it.name == output })
    val part = ReadPart.given(output.slot)
    val whole = scope.known(part) ?: normalize(given.slot.type)
    if (given.called == name.text) return whole
    scope.known(part.copy(fields = listOf(name.text)))?.let { return it }
    val field = fieldType(whole.nonNull(), name.text, name.span) ?: return ERROR
    return if (whole.isNullable) field.orNull() else field
}

/**
 * The field [name] of the event the entry of this formula is about, which it reads as the entries behind it do. Its fields
 * are fixed by its type, so nothing has to be remembered. Null where a local hides the event.
 */
internal fun Checker.eventField(
    name: Name,
    scope: Scope,
): FieldRead? {
    val event = scope.find(EVENT_SLOT)?.takeIf { it.isContext } ?: return null
    val type = event.type?.takeIf { it != ERROR } ?: return null
    val field = eventFields(type)[name.text] ?: return null
    trace.context += event.name
    return FieldRead(LocalRead(event.name, type, name.span), name.text, false, field, name.span)
}

/** Whether [name] alone reads a field of the event the entry of this formula is about, as [eventField] does. */
internal fun Checker.isEventField(
    name: String,
    scope: Scope,
): Boolean =
    scope
        .find(EVENT_SLOT)
        ?.takeIf { it.isContext }
        ?.type
        ?.let { name in eventFields(it) } == true

/** The fields of an event of [type], by name. */
internal fun Checker.eventFields(type: TypeUse): Map<String, TypeUse> =
    schema(recordBehind(type))?.fields.orEmpty().associate { it.key to normalize(readType(it.type)) }

/** The output a stored reference binds [name] to, or the field of it when that is what [name] is called after. */
internal fun Checker.storedOutput(
    name: Name,
    target: OutputName,
    key: String? = null,
): Named {
    answer(name, NameMeaning.Output(target), emptyList(), key = key)
    val output = outputs.firstOrNull { it.name == target }
    if (output == null) {
        report(name.span, "formula_output_unavailable", "No chain that gets here brings `${name.text}` along any more")
        return Named.Nothing
    }
    if (output.isConflicting) {
        conflict(output, name)
        return Named.Nothing
    }
    val whole = readOutput(output, name)
    if (output.isNamed || name.text == target.output) return Named.Value(whole)
    return outputField(whole, name)?.let { Named.Value(it) } ?: Named.Nothing
}

/**
 * What `entry.name` reads when [name] is no field of the entry [producer] itself: its output of that name, or that field
 * of the one output that has it. Null when it gives no such thing anywhere. An output it gives only elsewhere is reported.
 * An input is remembered as it is by its name alone, so both follow when its creator renames it.
 */
internal fun Checker.outputMember(
    producer: ResourceId,
    name: Name,
): CheckedExpression? {
    referenceAt[name.span]?.output?.let { stored ->
        val read = storedOutput(name, OutputName(producer, stored))
        return (read as? Named.Value)?.node ?: Invalid(ERROR, name.span)
    }
    val given = outputs.filter { it.name.producer == producer }
    given.firstOrNull { it.called == name.text }?.let { output ->
        if (output.isInput) answer(name, NameMeaning.Unknown, emptyList(), listOf(output.name))
        if (!output.isConflicting) return readOutput(output, name)
        conflict(output, name)
        return Invalid(ERROR, name.span)
    }
    if (name.text in environment.outputNames(producer)) {
        report(name.span, "formula_output_unavailable", "No chain that gets here brings `${name.text}` of this entry along")
        return Invalid(ERROR, name.span)
    }
    val having = given.filter { !it.isNamed && hasField(it, name.text) }
    if (having.size > 1) {
        val forms = having.map { "`${it.called}.${name.text}`" }.sorted()
        report(name.span, "formula_ambiguous_name", "Several of its outputs have `${name.text}`; write ${forms.joinToString(" or ")}")
        return Invalid(ERROR, name.span)
    }
    return having.singleOrNull()?.let { outputField(readOutput(it, name), name) }
}

private fun Checker.conflict(
    output: FormulaOutput,
    name: Name,
) {
    val types = (listOf(output.type) + output.others).joinToString(" and as ") { "`${shown(it)}`" }
    report(name.span, "formula_output_conflict", "Links of one entry give `${output.called}` as $types, so it has no one type")
}

/**
 * [output] with the type it has. That of a `let` follows from the changes it is in, which are asked only where the `let` always
 * comes along. Its entry is then on every way to here, so those changes never read back what this formula gives. Only what is
 * gone here for certain has a [FormulaOutput.loss] left, and what is perhaps gone may be null.
 */
internal fun Checker.typed(output: FormulaOutput): FormulaOutput {
    val type =
        when {
            !output.isKept -> output.type
            output.always -> environment.keptType(output.name) ?: ERROR
            else -> ERROR
        }
    val loss = output.loss?.takeIf { type != ERROR && endsForGood(type) } ?: return output.copy(type = type, loss = null)
    return if (loss.certain) output.copy(type = type) else output.copy(type = type.orNull(), loss = null)
}

private fun Checker.readOutput(
    found: FormulaOutput,
    name: Name,
): LocalRead {
    val output = typed(found)
    val slot = output.slot
    if (output.isKept && output.type.nonNull() is TypeUse.FunctionWrapper) {
        report(name.span, "formula_kept_function", "`${output.called}` is a function, which stays in the changes it is written in")
        return LocalRead(slot.name, ERROR, name.span)
    }
    output.loss?.let { loss ->
        val entries =
            loss.by
                .map { entry -> environment.nameOf(entry)?.let { "`$it`" } ?: "an entry without a name" }
                .distinct()
                .sorted()
                .joinToString(" and ")
        report(name.span, "formula_dropped", "`${output.called}` was dropped in $entries")
        return LocalRead(slot.name, ERROR, name.span)
    }
    if (!output.always) {
        report(
            name.span,
            "formula_output_sometimes",
            "Only some ways to get here bring `${output.called}`. Ask for it with an input where those ways come together",
            needsInput = true,
        )
    }
    trace.outputs += output
    trace.context += slot.name
    return LocalRead(slot.name, normalize(slot.type), name.span)
}

/** The field [name] of [output], null when the output is. A name that is no field of it any more is reported. */
private fun Checker.outputField(
    output: LocalRead,
    name: Name,
): FieldRead? {
    if (output.type == ERROR) return null
    val type = fieldType(output.type.nonNull(), name.text, name.span)
    if (type == null) {
        report(name.span, "formula_unknown_member", "${shown(output.type.nonNull())} has no member `${name.text}`")
        return null
    }
    val safe = output.type.isNullable
    return FieldRead(output, name.text, safe, if (safe) type.orNull() else type, name.span)
}
