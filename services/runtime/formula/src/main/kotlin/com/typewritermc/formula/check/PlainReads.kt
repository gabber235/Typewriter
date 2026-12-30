package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan

/** The part of a formula at [span] that reads [named], which a variable keeps, without a word for which value it wants. */
data class PlainRead(
    val named: NamedResource,
    val span: TextSpan,
)

/** Every plain read in these changes. What they write is none, also where they work it out from what it was. */
fun CheckedExpression.plainReads(): List<PlainRead> {
    val written = hashSetOf<TextSpan>()
    val found = linkedSetOf<PlainRead>()

    fun visit(part: CheckedExpression) {
        if (part is Assign) written += part.target.span
        val named =
            when (part) {
                is ResourceRead -> NamedResource(part.id, null, asked = part.asked)
                is ThingRead -> NamedResource(part.variable, part.name, isKept = true, asked = part.asked).takeUnless { part.isKey }
                else -> null
            }
        if (named != null && named.asked == null && part.span !in written) found += PlainRead(named, part.span)
        part.parts.forEach(::visit)
    }
    visit(this)
    return found.toList()
}
