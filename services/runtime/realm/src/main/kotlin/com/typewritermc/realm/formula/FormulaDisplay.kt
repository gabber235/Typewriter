package com.typewritermc.realm.formula

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.statedOver
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.types.toSkir
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The text a creator reads for the formula at [at]: derived, never stored. Layer 2 sends it in the WatchFormula
 * snapshot and maps diagnostic spans through [Displayed] as well. An editor asks for it through [shown].
 */
internal data class DisplayOf(
    val at: ValueLocation,
) : RealmQuery<String> {
    context(reads: RealmReads)
    override fun compute(): String =
        reads
            .read(FormulasOf(at.resource))
            .firstOrNull { it.at == at }
            ?.formula
            ?.displayed(at)
            ?.text
            .orEmpty()
}

/**
 * What the author of these unsaved edits reads for the formula here, where the saved state holds [saved], or null when
 * there is no formula. Text only they have is as they wrote it, without references: those it holds, if any, are still those
 * of the saved text, or what their editor states itself.
 */
context(reads: RealmReads)
internal fun ValueLocation.shown(saved: StoredFormula?): Displayed? {
    val formula = reads.read(FormulasOf(resource)).firstOrNull { it.at == this }?.formula ?: return null
    val unsaved = saved != null && (saved.source != formula.source || formula.statedOver(saved) != null)
    return if (unsaved) Displayed(formula.source, emptyList()) else formula.displayed(this)
}

/**
 * A formula's source with each filled reference showing its target's current name, and where each reference now sits.
 * [stored] holds, in the same order, where the source has them.
 */
internal data class Displayed(
    val text: String,
    val references: List<StoredReference>,
    val stored: List<TextSpan> = references.map { it.at },
)

/**
 * The one mapping from source to display. A filled reference shows the name the formula at [at] sees for its target, and
 * one to an input shows what the entry that asks for it calls it now, both written as source writes them. An emptied one,
 * a target out of scope, or an output, which is not named after its entry, keeps the text it covers. Spans are safe to
 * trust, because the realm wrote every stored reference. The text always reads back as this formula: a name gets the
 * backticks or the braces it needs where it stands.
 */
context(reads: RealmReads)
internal fun StoredFormula.displayed(at: ValueLocation): Displayed {
    val text = StringBuilder()
    val moved = mutableListOf<StoredReference>()
    val stored = mutableListOf<TextSpan>()
    var cursor = 0
    references
        .filter { it.at.start >= 0 && it.at.start < it.at.end && it.at.end <= source.length }
        .sortedBy { it.at.start }
        .groupBy { it.at }
        .values
        .forEach { here ->
            // Where a variable takes a key from has no text of its own, so it goes where the variable goes.
            val reference = here.firstOrNull { it.key == null } ?: return@forEach
            if (reference.at.start < cursor) return@forEach
            text.append(source, cursor, reference.at.start)
            val shown = reference.nameAt(at)?.let { writtenAt(reference.at, it) } ?: textAt(reference.at)
            // A hole without braces ends where a plain name does.
            val braced = shown.startsWith('`') && source.getOrNull(reference.at.start - 1) == '$'
            if (braced) text.append('{')
            val start = text.length
            text.append(shown)
            here.mapTo(moved) { it.copy(at = TextSpan(start, text.length)) }
            here.mapTo(stored) { it.at }
            if (braced) text.append('}')
            cursor = reference.at.end
        }
    text.append(source, cursor, source.length)
    return Displayed(text.toString(), moved, stored)
}

/** What the formula at [at] calls the target of this reference now, or null when it has no name of its own. */
context(reads: RealmReads)
private fun StoredReference.nameAt(at: ValueLocation): String? {
    val entry = target?.toSkir() ?: return null
    val output = output ?: return at.nameOf(entry)
    return reads.read(InputsOf(entry)).firstOrNull { it.key == output }?.name
}

/**
 * [name] as this source can write it at [span], or null when no source can. A plain name right against another word, which
 * only the backticks of the old one kept apart, keeps backticks.
 */
private fun StoredFormula.writtenAt(
    span: TextSpan,
    name: String,
): String? {
    if (name.isEmpty() || name.any { it == '`' || it == '\n' }) return null
    val beside = listOfNotNull(source.getOrNull(span.start - 1), source.getOrNull(span.end))
    return if (beside.any { it.isLetterOrDigit() || it.isSurrogate() || it == '_' }) "`$name`" else writtenName(name)
}

/** The name a formula at this location sees for [target]: the nearest level that holds it, with what that level includes. Null when it is out of scope. */
context(reads: RealmReads)
internal fun ValueLocation.nameOf(target: ResourceId): String? =
    levelsAt(this).firstNotNullOfOrNull { level ->
        withIncludes(level)
            .flatMap {
                reads
                    .read(ScopeHolders.row(HolderKey(it, target)))
                    .orEmpty()
                    .values
                    .flatten()
            }.minOrNull()
    }
