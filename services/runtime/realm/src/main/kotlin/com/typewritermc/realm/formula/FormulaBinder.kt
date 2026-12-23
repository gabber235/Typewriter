package com.typewritermc.realm.formula

import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.formula.check.NameAnswer
import com.typewritermc.formula.check.NameMeaning
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.check.check
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.SourceFormulaEnvironment
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.formula.values.formulaSites
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.holds
import com.typewritermc.types.toSkir
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * The realm owned writes that follow an accepted edit: [candidate] is the view the edit leaves, [changed] what it
 * changed. What finding them did on the graph is counted on [work].
 */
internal fun interface CommitRepairs {
    fun intents(
        saved: AuthoringView,
        candidate: AuthoringView,
        changed: Set<ResourceId>,
        work: GraphWork,
    ): List<EditIntent>
}

/** The binder over this store's graph. */
internal fun AuthoringViewStore.commitRepairs(): CommitRepairs =
    CommitRepairs {
        saved,
        candidate,
        changed,
        work,
        ->
        repairIntents(saved, candidate, changed, work)
    }

/**
 * The names a formula saved at [resource] left without a target, as the check looked them up, and whether one of them
 * has exactly one candidate.
 */
internal data class Unbound(
    val names: Set<String>,
    val bindable: Boolean,
)

/**
 * The formulas of each resource whose check on saved state left a name without a target, one row per resource root
 * that has any. Bindable means a commit that failed to bind left it, so the next commit binds it whatever it changes.
 * On the live graph, so it stays warm, and a commit reads the rows of the resources it changed again, not every one.
 */
internal data object UnboundFormulas : EachTable<RealmEnvironment, ValueLocation, ValueShape, Map<ValueLocation, Unbound>> {
    override val source = RecordValues

    override fun covers(
        key: ValueLocation,
        row: ValueShape,
    ): Boolean = key.path.segments.isEmpty()

    context(reads: RealmReads)
    override fun derive(
        key: ValueLocation,
        row: ValueShape,
    ): Map<ValueLocation, Unbound>? =
        reads
            .read(FormulasOf(key.resource))
            .mapNotNull { site ->
                val names =
                    reads
                        .read(CheckFormula(site.at))
                        ?.names
                        .orEmpty()
                        .filter { it.meaning.isUnbound() }
                if (names.isEmpty()) return@mapNotNull null
                site.at to Unbound(names = names.mapTo(linkedSetOf()) { it.name }, bindable = names.any { it.candidates.size == 1 })
            }.toMap()
            .ifEmpty { null }
}

private fun NameMeaning.isUnbound(): Boolean = this is NameMeaning.Unknown || this is NameMeaning.Deleted

/** Why a formula is being bound. A candidate has one reason; edited wins over emptied. */
private sealed interface BindingReason {
    /** The source changed, so every name binds afresh, and a container name beats a provider. */
    data object Edited : BindingReason

    /** A name had no target on saved state; only such names bind. */
    data object Broken : BindingReason

    /** A delete just emptied a reference: the formula is sealed to the text the creator last saw. */
    data class Emptied(
        val lastSeen: Displayed,
    ) : BindingReason
}

/**
 * Realm owned writes that follow a creator's edit; they never decide whether it is accepted. Candidates come from
 * what is already known: formulas the edit changed or emptied, and saved broken formulas for which one of their
 * unbound names means something else in [proposed]. A commit that touches no formula in a realm without broken
 * formulas forks nothing, parses nothing and runs no hook on a warm memo. Answers in [proposed] and binding read the
 * one fork at it, made on first need. When [proposed] is the view the commit installs, install merges that fork into
 * the live graph; when binding writes more, the commit installs a new view and the fork goes with [proposed]. Every
 * read is counted on [work].
 */
internal fun AuthoringViewStore.repairIntents(
    saved: AuthoringView,
    proposed: AuthoringView,
    changed: Set<ResourceId>,
    work: GraphWork,
): List<EditIntent> {
    val (edited, emptied) = touchedFormulas(saved, proposed, changed)
    val (broken, lastSeen) =
        pin(work).use { pinned ->
            with(pinned.reads) {
                brokenFormulas(proposed, work) to
                    emptied.mapValues { (at, formula) -> formula.displayed(at) }
            }
        }
    val candidates = edited + emptied.keys + broken
    if (candidates.isEmpty()) return emptyList()
    val after = forkAt(proposed).pin(work)
    return candidates.mapNotNull { at ->
        val site = after.read(FormulasOf(at.resource)).firstOrNull { it.at == at }?.takeUnless { it.computedAtFunction }
        val reason =
            when (at) {
                in edited -> BindingReason.Edited
                in emptied -> BindingReason.Emptied(lastSeen.getValue(at))
                else -> BindingReason.Broken
            }
        site?.let { at.bound(it, reason, proposed, after) }?.takeIf { it != site.formula }?.let { wanted ->
            EditIntent.createSetValue(at = at, value = wanted.toDataValue(proposed.catalog, at.resource))
        }
    }
}

/** What an edit did to the formulas of [changed]: those whose text it set, and those a delete emptied, with their saved form. */
private data class TouchedFormulas(
    val edited: Set<ValueLocation>,
    val emptied: Map<ValueLocation, StoredFormula>,
)

private fun touchedFormulas(
    saved: AuthoringView,
    proposed: AuthoringView,
    changed: Set<ResourceId>,
): TouchedFormulas {
    val edited = linkedSetOf<ValueLocation>()
    val emptied = linkedMapOf<ValueLocation, StoredFormula>()
    changed.forEach { id ->
        val record = proposed.resources[id] ?: return@forEach
        val before = saved.resources[id]
        val savedFormulas = before?.formulaSites(id, saved.catalog.checked).orEmpty().associate { it.at to it.formula }
        record.formulaSites(id, proposed.catalog.checked).forEach { site ->
            val old = savedFormulas[site.at]
            when {
                before == null -> if (site.formula.references.isEmpty()) edited += site.at
                old == null || old.source != site.formula.source -> edited += site.at
                site.formula.emptiedFrom(old) -> emptied[site.at] = old
            }
        }
    }
    return TouchedFormulas(edited, emptied)
}

/** Whether this formula is [old] with a reference a delete just emptied. */
private fun StoredFormula.emptiedFrom(old: StoredFormula): Boolean =
    old.references.any { saved -> saved.target != null && references.any { it.at == saved.at && it.target == null } }

/**
 * Saved formulas with an unbound name that this commit may bind: a bindable one, or one for which an unbound name
 * means something else in [proposed]. Only those names' answers are compared, as check evidence holds them, so the
 * comparison stops at each name's answer and never reads the scope around it. [proposed] answers names through its
 * fork, made only when a broken formula exists, counting the work on [work].
 */
context(reads: RealmReads)
private fun brokenFormulas(
    proposed: AuthoringView,
    work: GraphWork,
): List<ValueLocation> {
    val answers = proposed.answering(work)
    return reads
        .read(UnboundFormulas.rows())
        .values
        .flatMap { it.entries }
        .filter { (at, unbound) -> unbound.bindable || !proposed.facts.holds(unbound.names.map { NameAt(at, it).entry() }, answers) }
        .map { it.key }
}

/** The formula [site] should hold in [proposed], read through [reads] over that view. */
private fun ValueLocation.bound(
    site: FormulaSite,
    reason: BindingReason,
    proposed: AuthoringView,
    reads: RealmReads,
): StoredFormula {
    // One binding per round, earliest first, then a recheck: a name read before another can change what that one
    // means (a bound `when` subject turns `is Open` into a case), so later answers are only trusted after it binds.
    var current = reason.startingFrom(site.formula, proposed)
    repeat(current.source.length + 1) {
        val checked = with(SourceFormulaEnvironment(this, reads)) { current.check(site.expected) }
        val round = checked.names.sortedBy { it.span.start }.fold(BindingRound()) { round, answer -> round.after(answer, reason) }
        current = current.copy(references = round.references())
        if (round.next == null) return current
    }
    return current
}

/** The formula binding starts from: no references for edited text, the saved ones for a broken formula, and the text last seen for an emptied one. */
private fun BindingReason.startingFrom(
    formula: StoredFormula,
    proposed: AuthoringView,
): StoredFormula =
    when (this) {
        is BindingReason.Edited -> {
            formula.copy(references = emptyList())
        }

        is BindingReason.Broken -> {
            formula
        }

        is BindingReason.Emptied -> {
            val gone = { reference: StoredReference -> reference.target?.toSkir()?.let(proposed.resources::containsKey) == false }
            StoredFormula(lastSeen.text, lastSeen.references.map { if (gone(it)) it.copy(target = null) else it })
        }
    }

/** One binding round: the references kept as they are, and the one new binding it adds, if any. */
private data class BindingRound(
    val kept: List<StoredReference> = emptyList(),
    val next: StoredReference? = null,
) {
    fun after(
        answer: NameAnswer,
        reason: BindingReason,
    ): BindingRound {
        val only = answer.candidates.singleOrNull()?.let { StoredReference(answer.span, it) }
        val open = next == null && only != null
        return when (val meaning = answer.meaning) {
            is NameMeaning.Resource -> copy(kept = kept + StoredReference(answer.span, meaning.id))

            // An emptied reference with no single candidate stays stored, reported once by ContentFindings.
            is NameMeaning.Deleted -> if (open) copy(next = only) else copy(kept = kept + StoredReference(answer.span, null))

            is NameMeaning.Unknown -> if (open) copy(next = only) else this

            is NameMeaning.Provider, is NameMeaning.CatalogType -> if (open && reason is BindingReason.Edited) copy(next = only) else this

            is NameMeaning.Local, is NameMeaning.Parameter, is NameMeaning.Case -> this
        }
    }

    fun references(): List<StoredReference> = (kept + listOfNotNull(next)).distinctBy { it.at }.sortedBy { it.at.start }
}
