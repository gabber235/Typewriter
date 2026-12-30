package com.typewritermc.realm.formula

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.isMember
import com.typewritermc.formula.check.statedOver
import com.typewritermc.formula.syntax.readName
import com.typewritermc.formula.syntax.writtenName
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.OwnerChain
import com.typewritermc.realm.authoring.ImportedBooks
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.importerOf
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
 * [stored] holds, in the same order, where the source has them. An entry only the text names has the place of the name after it.
 */
internal data class Displayed(
    val text: String,
    val references: List<StoredReference>,
    val stored: List<TextSpan> = references.map { it.at },
)

/**
 * The one mapping from source to display. A filled reference shows the name the formula at [at] sees for its target, and
 * one to an input shows what the entry that asks for it calls it now, both written as source writes them. Where a later
 * input has that name by now, the name of its own entry comes before it. An emptied one,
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
            // Where a name takes a key from has no text of its own, so it goes where that name goes.
            val reference = here.firstOrNull { it.key == null } ?: here.first()
            if (reference.at.start < cursor) return@forEach
            text.append(source, cursor, reference.at.start)
            val shown = shownFor(reference, at)
            if (shown.braced) text.append('{')
            if (shown.entry != null) {
                moved += StoredReference(TextSpan(text.length, text.length + shown.entry.length), reference.target)
                stored += reference.at
                text.append(shown.entry).append('.')
            }
            val start = text.length
            text.append(shown.name)
            here.mapTo(moved) { it.copy(at = TextSpan(start, text.length)) }
            here.mapTo(stored) { it.at }
            if (shown.braced) text.append('}')
            cursor = reference.at.end
        }
    text.append(source, cursor, source.length)
    return Displayed(text.toString(), moved, stored)
}

/** What a creator reads where a reference is: its [name], after the [entry] it is of when that has to say which, in braces when [braced]. */
private class ShownName(
    val name: String,
    val entry: String?,
    val braced: Boolean,
)

context(reads: RealmReads)
private fun StoredFormula.shownFor(
    reference: StoredReference,
    at: ValueLocation,
): ShownName {
    val named = reference.target?.takeIf { reference.key == null && reference.output == null }
    val current =
        if (named != null) nameShown(reference.at, named.toSkir(), at) else reference.inputName()?.let { writtenAt(reference.at, it) }
    val name = current ?: textAt(reference.at)
    val entry = current?.let { entryBefore(reference, at) }
    // A hole without braces ends where a plain name does.
    val braced = (entry != null || name.startsWith('`')) && source.getOrNull(reference.at.start - 1) == '$'
    return ShownName(name, entry, braced)
}

/** What the entry this reference takes an input of calls it now, or null when it is no input. */
context(reads: RealmReads)
private fun StoredReference.inputName(): String? {
    val entry = target?.takeIf { key == null }?.toSkir() ?: return null
    return reads.read(InputsOf(entry)).firstOrNull { it.key == output }?.name
}

/**
 * The name of the entry that has to stand before [reference], since the name of its input alone means another one here by
 * now. Null when that name still means it, and when the entry stands there already.
 */
context(reads: RealmReads)
private fun StoredFormula.entryBefore(
    reference: StoredReference,
    at: ValueLocation,
): String? {
    val entry = reference.target ?: return null
    val output = reference.output ?: return null
    val site = reads.read(FormulasOf(at.resource)).firstOrNull { it.at == at } ?: return null
    val given = reads.read(ReadableOutputs(at.resource, site.place))
    val read = given.firstOrNull { it.name == OutputName(entry, output) } ?: return null
    if (given.none { it != read && it.called == read.called && !it.isCovered } && !read.isCovered) return null
    val written = references.any { it.output == null && it.target == reference.target && source.isMember(it.at, reference.at) }
    return if (written) null else at.nameOf(entry.toSkir())?.let(::writtenName)
}

/**
 * What stands at [span] for [target] in the formula at [at]: its name now, behind that of its book where the creator wrote it
 * so. A target that came into the book of the formula itself no longer has a book to name. Null when it is out of scope.
 */
context(reads: RealmReads)
private fun StoredFormula.nameShown(
    span: TextSpan,
    target: ResourceId,
    at: ValueLocation,
): String? {
    val name = at.nameOf(target) ?: return null
    val book = if (readName(textAt(span))?.book == null) null else at.bookOf(target)
    val parts = listOfNotNull(book, name).map { writtenAt(span, it) ?: return null }
    return parts.joinToString(".")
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
    levelsAt(this).firstNotNullOfOrNull { nameOn(it, target) }
        ?: nameOn(importedBooksWith(target).flatMap { contentsOf(it) }, target)
        ?: reusableBookNamesAt(this).filterValues { target in it }.keys.minOrNull()

context(reads: RealmReads)
private fun nameOn(
    levels: Collection<LevelKey>,
    target: ResourceId,
): String? =
    levels
        .flatMap {
            reads
                .read(ScopeHolders.row(HolderKey(it, target)))
                .orEmpty()
                .values
                .flatten()
        }.minOrNull()

/** The books imported at this location that hold [target]. */
context(reads: RealmReads)
private fun ValueLocation.importedBooksWith(target: ResourceId): List<ResourceId> {
    val imported = importerOf(resource)?.let { reads.read(ImportedBooks(it)) }.orEmpty()
    return reads.read(OwnerChain(target)).filter { it in imported }
}

/** What the imported book that holds [target] goes by at this location, the first of its names, or null when none does. */
context(reads: RealmReads)
internal fun ValueLocation.bookOf(target: ResourceId): String? {
    val holders = importedBooksWith(target)
    return bookNamesAt(this).filterValues { books -> books.any { it in holders } }.keys.minOrNull()
}
