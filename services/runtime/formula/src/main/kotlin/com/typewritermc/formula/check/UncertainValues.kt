package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.types.ResourceId
import skirout.editor.v1.type_catalog.TypeUse

/** A value a chain brings along: what an entry gives as [output], or the [field] of that. */
data class ChainValue(
    val output: OutputName,
    val field: String? = null,
)

/**
 * A [value] of [type], from [output], that a formula reads at [places] while only some of the ways to it bring it. The type of
 * a `let` is not known here.
 */
data class UncertainValue(
    val value: ChainValue,
    val output: FormulaOutput,
    val type: TypeUse,
    val places: List<Place>,
) {
    /** What a formula calls it: the key a variable takes it by, else its own name. */
    val name: String get() = places.firstNotNullOfOrNull { it.key } ?: value.field ?: output.called

    /** Where it is written, or with a [key] the variable that takes it from the chain by that name. */
    data class Place(
        val span: TextSpan,
        val key: String?,
    )
}

/**
 * The values this formula, written as [source], reads that not every way brings. Of an output with fields, only the field
 * it reads is one: what an event tells is a value of its own, while an input goes on whole, as the creator asked for it.
 */
fun CheckedFormula.uncertainValues(source: String): List<UncertainValue> {
    val uncertain = reads.outputs.filter { !it.always && !it.isConflicting }.associateBy { it.name }
    val found = mutableListOf<Pair<ChainValue, CheckedExpression>>()
    val open = ArrayDeque(listOf(tree))
    while (open.isNotEmpty()) {
        val node = open.removeFirst()
        val value = node.chainValue()?.takeIf { it.field == null || uncertain[it.output]?.isNamed == false }
        if (value == null) {
            open += if (node is Invalid) node.checked else node.parts
        } else if (uncertain[value.output]?.isKept == true || (value.output in uncertain && node.type != ERROR)) {
            found += value to node
        }
    }
    return found.groupBy({ it.first }, { it.second }).map { (value, nodes) ->
        // Where a formula found it not to be null it reads a narrower type than the chain brings.
        val type = nodes.firstOrNull { it.type.isNullable } ?: nodes.first()
        UncertainValue(value, uncertain.getValue(value.output), type.type, nodes.map { placeOf(it.span, value.output, source) }.distinct())
    }
}

/** Whether this whole formula, on a link of [from], gives [value] and nothing else. */
fun CheckedFormula.passesOn(
    value: ChainValue,
    from: ResourceId,
): Boolean = problems.isEmpty() && tree.chainValue(from) == value

/** What the chain brings that this reads, where [own] is the entry whose event a link of it reads directly. */
private fun CheckedExpression.chainValue(own: ResourceId? = null): ChainValue? =
    when (this) {
        is LocalRead -> (OutputName.of(name) ?: own?.takeIf { name == EVENT_SLOT }?.let { OutputName(it, name) })?.let(::ChainValue)
        is FieldRead -> (target as? LocalRead)?.chainValue(own)?.copy(field = field)
        else -> null
    }

/** The place of a read at [span], which begins at the entry it comes from when that is written before it. */
private fun CheckedFormula.placeOf(
    span: TextSpan,
    output: OutputName,
    source: String,
): UncertainValue.Place {
    names.firstOrNull { it.span == span && it.key != null && it.meaning == NameMeaning.Output(output) }?.let {
        return UncertainValue.Place(span, it.key)
    }
    val entry =
        names.firstOrNull { name ->
            name.meaning == NameMeaning.Resource(output.producer) &&
                source.isMember(name.span, span)
        }
    return UncertainValue.Place(TextSpan(entry?.span?.start ?: span.start, span.end), key = null)
}

/** Whether the name at [name] in this source stands after the dot of what is at [target]. */
fun String.isMember(
    target: TextSpan,
    name: TextSpan,
): Boolean = target.end < name.start && substring(target.end, name.start).trim() in MEMBER_ACCESS

private val MEMBER_ACCESS = setOf(".", "?.")
