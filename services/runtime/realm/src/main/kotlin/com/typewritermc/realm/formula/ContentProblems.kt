package com.typewritermc.realm.formula

import com.typewritermc.authoring.Misfit
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmReads
import skirout.editor.v1.type_catalog.ValueLocation

/** What is wrong with one resource's content: its [misfits], and where a formula of it does not check. */
internal data class ContentProblems(
    val misfits: Set<Misfit>,
    val formulas: Set<ValueLocation>,
)

/**
 * The [ContentProblems] of each resource that has any, one row per resource root. Its change log names the resources a
 * change breaks from a distance, through a declaration or a name they read, without checking every resource again.
 */
internal data object BrokenContent : EachTable<RealmEnvironment, ValueLocation, ValueShape, ContentProblems> {
    override val source = RecordValues

    override fun covers(
        key: ValueLocation,
        row: ValueShape,
    ): Boolean = key.path.segments.isEmpty()

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: ValueShape,
    ): ContentProblems? {
        val misfits = reads.read(MisfitsOf(key.resource)).toSet()
        val formulas =
            reads
                .read(FormulasOf(key.resource))
                .map { it.at }
                .filterTo(linkedSetOf()) { at -> !reads.read(CheckFormula(at))?.problems.isNullOrEmpty() }
        return ContentProblems(misfits, formulas).takeIf { misfits.isNotEmpty() || formulas.isNotEmpty() }
    }
}
