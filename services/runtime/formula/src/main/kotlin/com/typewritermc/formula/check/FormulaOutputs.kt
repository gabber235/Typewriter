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
 * An output a formula can read where it runs. One that not [always] comes along reads as null when it did not. Links of one
 * entry can give it under one name with [others] than [type]. No formula can then read it, since it has no one type.
 */
data class FormulaOutput(
    val name: OutputName,
    val type: TypeUse,
    val always: Boolean,
    val others: List<TypeUse> = emptyList(),
) {
    val isConflicting: Boolean get() = others.isNotEmpty()

    val slot: FunctionParameterUse get() = FunctionParameterUse(name = name.slot, type = if (always) type else type.orNull())
}

/** Whether this slot holds an output that may not have come along, or the engine of one, which then reads as null. */
val FunctionParameterUse.mayBeAbsent: Boolean get() = !isDeclared && type.isNullable

/** Whether the position of the formula declares this slot, unlike that of an output or an engine. */
val FunctionParameterUse.isDeclared: Boolean get() = OutputName.of(name) == null && EngineSlot.of(name) == null

/**
 * The outputs [name] can mean where no stored reference says which: those called that, and with [fields] also, when there
 * are none, those with a field called that.
 */
internal fun Checker.outputsNamed(
    name: String,
    fields: Boolean = false,
): List<OutputName> {
    val called = outputs.filter { it.name.output == name }
    if (called.isNotEmpty() || !fields) return called.map { it.name }
    return outputs.filter { hasField(it, name) }.map { it.name }
}

private fun Checker.hasField(
    output: FormulaOutput,
    name: String,
): Boolean = !output.isConflicting && schema(recordBehind(normalize(output.type.nonNull())))?.fields.orEmpty().any { it.key == name }

/** The output a stored reference binds [name] to, or the field of it when that is what [name] is called after. */
internal fun Checker.storedOutput(
    name: Name,
    target: OutputName,
    narrowed: TypeUse?,
): Named {
    answer(name, NameMeaning.Output(target), emptyList())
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
    if (name.text == target.output) return Named.Value(if (narrowed == null) whole else whole.copy(type = narrowed))
    return outputField(whole, name)?.let { Named.Value(if (narrowed == null) it else it.copy(type = narrowed)) } ?: Named.Nothing
}

/**
 * What `entry.name` reads when [name] is no field of the entry [producer] itself: its output of that name, or that field
 * of the one output that has it. Null when it gives no such thing anywhere. An output it gives only elsewhere is reported.
 */
internal fun Checker.outputMember(
    producer: ResourceId,
    name: Name,
): CheckedExpression? {
    val given = outputs.filter { it.name.producer == producer }
    given.firstOrNull { it.name.output == name.text }?.let { output ->
        if (!output.isConflicting) return readOutput(output, name)
        conflict(output, name)
        return Invalid(ERROR, name.span)
    }
    if (name.text in environment.outputNames(producer)) {
        report(name.span, "formula_output_unavailable", "No chain that gets here brings `${name.text}` of this entry along")
        return Invalid(ERROR, name.span)
    }
    val having = given.filter { hasField(it, name.text) }
    if (having.size > 1) {
        val forms = having.map { "`${it.name.output}.${name.text}`" }.sorted()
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
    report(name.span, "formula_output_conflict", "Links of one entry give `${output.name.output}` as $types, so it has no one type")
}

private fun Checker.readOutput(
    output: FormulaOutput,
    name: Name,
): LocalRead {
    val slot = output.slot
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
