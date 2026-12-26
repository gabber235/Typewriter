package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.types.ResourceId

/** What the text at [span] gives: a value of [type], which with a [producer] is what that entry gave the chain. */
data class FormulaPart(
    val span: TextSpan,
    val type: String,
    val producer: ResourceId? = null,
)

/**
 * The parts of this formula that give a value, outermost first and one for each span. The innermost one around a place says
 * what stands there. A part that did not check has a problem instead, while what did check inside it is still here.
 */
fun CheckedFormula.parts(): List<FormulaPart> {
    val found = linkedMapOf<TextSpan, FormulaPart>()
    val open = ArrayDeque(listOf(tree))
    while (open.isNotEmpty()) {
        val node = open.removeFirst()
        open += if (node is Invalid) node.checked else node.parts
        if (node.type == ERROR || node.isImplicit()) continue
        val part = FormulaPart(node.span, shown(node.type), (node as? LocalRead)?.let { OutputName.of(it.name)?.producer })
        // A field named without its output reads the output at the same place, which says the entry it comes from.
        found[node.span] = found[node.span]?.let { it.copy(producer = it.producer ?: part.producer) } ?: part
    }
    return found.values.toList()
}

/** The checker supplies the subject of a when and the conversion of a template hole to text. */
private fun CheckedExpression.isImplicit(): Boolean = (this is LocalRead && name == SUBJECT) || (this is FunctionCall && implicit)
