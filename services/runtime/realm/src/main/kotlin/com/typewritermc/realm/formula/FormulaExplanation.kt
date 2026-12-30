package com.typewritermc.realm.formula

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.CheckedExpression
import com.typewritermc.formula.check.FormulaPart
import com.typewritermc.formula.check.FormulaProblem
import com.typewritermc.formula.check.ReadAs
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.parts
import com.typewritermc.formula.check.plainReads
import com.typewritermc.formula.values.checked
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.types.toSkir
import skirout.editor.v1.diagnostic.DiagnosticSeverity
import skirout.editor.v1.type_catalog.ValueLocation

/** What is wrong with the text of a formula, what each of its [parts] gives, and what its author may not expect of it. */
internal data class FormulaExplanation(
    val problems: List<FormulaProblem>,
    val parts: List<ExplainedPart>,
    val notes: List<ExplainedNote> = emptyList(),
)

/** What the author of a formula may not expect of the text at [span], and the [other] text there that reads what they may want. */
internal data class ExplainedNote(
    val span: TextSpan,
    val message: String,
    val other: String,
)

/** One part of a formula, with the name of the entry it comes [from] where an entry gave it. */
internal data class ExplainedPart(
    val part: FormulaPart,
    val from: String?,
)

/**
 * What [source], the text a creator has at this formula, is once saved, where [saved] holds it until then. Null when no
 * formula can be here, and nothing for one that is never checked.
 */
context(reads: RealmReads)
internal fun ValueLocation.explained(
    source: String,
    saved: StoredFormula?,
): FormulaExplanation? {
    val site = siteHere() ?: return null
    if (site.computedAtFunction || source.isBlank()) return FormulaExplanation(emptyList(), emptyList())
    val typed = site.boundAs(source, saved?.let { site.keptOf(it, source) })
    val checked = site.checked(this, typed)
    val onServers = if (checked.problems.isEmpty()) checked.tree.serverProblems(this) else emptyList()
    return FormulaExplanation(
        problems = (typed.deletedNames() + checked.problems + onServers).sortedBy { it.span.start },
        parts = checked.parts().map { part -> ExplainedPart(part, part.producer?.let { nameOf(it.toSkir()) }) },
        notes = if (site.changes) checked.tree.savedReads(source) else emptyList(),
    )
}

/** A note for each plain read in these changes of what an override changes: changes read what is saved, if anything is. */
context(reads: RealmReads)
private fun CheckedExpression.savedReads(source: String): List<ExplainedNote> =
    plainReads().filterNot { (named) -> valuesOf(reads).isGiven(named.id.toSkir()) }.mapNotNull { (named, span) ->
        val by = changedBy(named).ifEmpty { return@mapNotNull null }.joinToString(" and ") { "`${nameOf(it)}`" }
        val written = source.substring(span.start, span.end)
        val current = "$written.${ReadAs.CURRENT.word}"
        // Text takes a name right behind the sign that starts it, and anything longer only between braces.
        val inText = source.getOrNull(span.start - 1) == '$'
        ExplainedNote(
            span,
            "This reads what is saved. $by can change what a player sees, which is `$current`.",
            if (inText) "{$current}" else current,
        )
    }

/**
 * What is wrong on the servers with each value this formula at [at] writes out by name, where it is written. A value written
 * inside a larger one is marked itself, and the larger one only for what is wrong with it as a whole. Only what blocks
 * publication is here: a problem in a text cannot say that it only warns, so the finding of the resource says the rest.
 */
context(reads: RealmReads)
private fun CheckedExpression.serverProblems(at: ValueLocation): List<FormulaProblem> {
    val held = writtenOnServers(this, at).flatMap { found -> found.values.map { it to found.written } }
    return held
        .filterNot { (value, written) -> held.any { (other, inner) -> other == value && inner.value.span.isInside(written.value.span) } }
        .flatMap { (value, written) ->
            findingsOn(value, Reached(listOf(written.conditions)))
                .filter { it.severity == DiagnosticSeverity.ERROR && it.code != SERVERS_UNREAD }
                .map { FormulaProblem(written.value.span, it.code, it.message) }
        }.distinct()
}

private fun TextSpan.isInside(other: TextSpan): Boolean = this != other && start >= other.start && end <= other.end

/** A problem for each name whose target a delete took. The checker leaves these out, since the reference says it. */
internal fun StoredFormula.deletedNames(): List<FormulaProblem> =
    references.filter { it.target == null && it.at.start < it.at.end }.map { deleted ->
        val name = unquoted(textAt(deleted.at))
        val message = if (deleted.output == null) "`$name` was deleted." else "The entry that gave `$name` was deleted."
        FormulaProblem(deleted.at, "formula_deleted_reference", message)
    }
