package com.typewritermc.formula.check

import com.typewritermc.formula.TextSpan
import com.typewritermc.types.ResourceId

/**
 * A name's range in a formula's source and the resource it names, or with an [output] what that resource gives a chain
 * under that name. [target] is null once a delete emptied it. With a [key] it says where the variable named at the same
 * place takes that key from, which no text shows, so a formula keeps reading the same one.
 */
data class StoredReference(
    val at: TextSpan,
    val target: ResourceId?,
    val output: String? = null,
    val key: String? = null,
) {
    /** What it refers to, wherever it stands. */
    internal val meaning: Triple<ResourceId?, String?, String?> get() = Triple(target, output, key)
}

/**
 * A formula as the realm stores it: its source and its references, emptied ones included. An emptied reference is
 * stored as an unfilled link, which a Kotlin [com.typewritermc.formula.Formula] cannot hold, so the checker reads this.
 */
data class StoredFormula(
    val source: String,
    val references: List<StoredReference> = emptyList(),
) {
    /** The text the reference at [span] covers. */
    fun textAt(span: TextSpan): String =
        source.substring(span.start.coerceIn(0, source.length), span.end.coerceIn(span.start.coerceIn(0, source.length), source.length))
}

/**
 * A creator edits text that shows names as they are now, so text alone cannot say which names they left as they were: two
 * elements can have swapped names. An editor therefore states it. The references of the formula it sends stand where those
 * names are in the new text, and this mark among them, which covers no text, tells them from references an edit of the
 * source alone left behind. The mark is never stored.
 */
private val STATED = StoredReference(TextSpan(0, 0), null)

/** This text with [kept] stated as the names its creator left alone. */
fun StoredFormula.restating(kept: List<StoredReference>): StoredFormula = copy(references = listOf(STATED) + kept)

/**
 * What this formula states over [saved], without the mark, or null when it states nothing. A statement only moves what
 * [saved] already refers to, so one that names anything else, or covers text twice or none, counts as nothing stated.
 */
fun StoredFormula.statedOver(saved: StoredFormula): StoredFormula? {
    if (STATED !in references) return null
    val kept = (references - STATED).sortedBy { it.at.start }
    val known = saved.references.mapTo(hashSetOf()) { it.meaning }
    val inText = kept.all { it.at.start >= 0 && it.at.start < it.at.end && it.at.end <= source.length }
    val apart = kept.distinctBy { it.at to it.key }.size == kept.size && kept.map { it.at }.distinct().areApart()
    return copy(references = kept).takeIf { inText && apart && kept.all { it.meaning in known } }
}

private fun List<TextSpan>.areApart(): Boolean = zipWithNext().all { (one, next) -> one.end <= next.start }
