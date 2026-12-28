package com.typewritermc.realm.formula

import com.typewritermc.formula.TextSpan
import com.typewritermc.formula.check.NameAnswer
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.values.checked
import com.typewritermc.formula.values.formulaSites
import com.typewritermc.realm.authoring.AuthoringView
import skirout.editor.v1.type_catalog.ValueLocation

/**
 * What the names of [written], the new text of a formula, already meant in [before], the text its creator changed. A
 * creator sends text alone, and a name can by now belong to something else, or to more than one thing, so only this says
 * what a name they left alone is.
 */
internal class KeptNames(
    private val written: String,
    private val before: Displayed,
) {
    /** The name each reference stands for in the text before, however it was quoted there. */
    private val called = before.references.filter { it.key == null }.associateWith { unquoted(before.textAt(it.at)) }

    /** How much text both start with, and how much both end with. The two overlap where a repeated part was added or removed. */
    private val head = written.commonPrefixWith(before.text).length
    private val tail = written.commonSuffixWith(before.text).length

    /** How many of the names it had the new text still says. */
    val found: Int get() = called.values.count { it in written }

    /** How much text lies between what both start and end with. */
    val changed: Int get() = maxOf(written.length, before.text.length) - minOf(head + tail, written.length, before.text.length)

    /** What the name [answer] is about keeps, which for a key is where the variable it belongs to took that from. */
    fun of(answer: NameAnswer): StoredReference? {
        val key = answer.key ?: return at(answer.span)
        val variable = kept(answer.span) ?: return null
        return before.references.firstOrNull { it.at == variable.at && it.key == key }?.copy(at = answer.span)
    }

    fun at(span: TextSpan): StoredReference? = kept(span)?.copy(at = span)

    /**
     * The reference the name at [span] keeps: that of the same name where nothing around it changed, else the one thing
     * that name stood for anywhere in the text. Null for a new name, and where one name stood for two things and the
     * change does not say which is left, so that name is bound as a new one. In text that did not change each name keeps its
     * own reference or has none. The target is null where a delete took it: a name left alone then stays deleted.
     */
    private fun kept(span: TextSpan): StoredReference? {
        val moved = before.text.length - written.length
        val there = TextSpan(span.start + moved, span.end + moved)
        val name = unquoted(written.substring(span.start, span.end))
        val same = called.keys.filter { called[it] == name }
        val inPlace = same.filter { (it.at == span && span.end <= head) || (it.at == there && span.start >= written.length - tail) }
        return inPlace
            .ifEmpty { if (written == before.text) emptyList() else same }
            .distinctBy { reference -> Triple(reference.target, reference.output, before.keysOf(reference)) }
            .singleOrNull()
    }
}

/** Where the variable this [reference] names takes its keys from. */
private fun Displayed.keysOf(reference: StoredReference): Set<StoredReference> =
    references.filter { it.at == reference.at && it.key != null }.mapTo(hashSetOf()) { it.copy(at = TextSpan(0, 0)) }

internal fun Displayed.textAt(span: TextSpan) = text.substring(span.start, span.end)

/** The name [written] writes, without the backticks around a quoted one. */
internal fun unquoted(written: String): String =
    if (written.length > 2 && written.startsWith('`') && written.endsWith('`')) written.substring(1, written.length - 1) else written

/**
 * What the names of [written] keep from whichever of [seen] it was most likely written from: the one most of whose names
 * it still says, then the one it changes least, then the first. A creator edits the text they saw, and that may be from
 * before a rename they had not seen yet.
 */
internal fun keptNames(
    written: String,
    seen: List<Displayed>,
): KeptNames? = seen.map { KeptNames(written, it) }.minWithOrNull(compareBy({ -it.found }, { it.changed }))

/** This formula as it is stored, before any name is shown as it is now. */
internal fun StoredFormula.asStored(): Displayed =
    Displayed(source, references.filter { it.at.start >= 0 && it.at.start < it.at.end && it.at.end <= source.length })

/** The formula this view holds at [at], or null when it holds none there. */
internal fun AuthoringView.formulaAt(at: ValueLocation): StoredFormula? =
    resources[at.resource]?.formulaSites(at.resource, catalog.checked)?.firstOrNull { it.at == at }?.formula
