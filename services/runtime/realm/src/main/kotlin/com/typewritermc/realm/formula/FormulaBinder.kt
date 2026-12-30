package com.typewritermc.realm.formula

import com.typewritermc.authoring.edit.toDataValue
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.check.NameAnswer
import com.typewritermc.formula.check.NameMeaning
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.check.StoredReference
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.syntax.readName
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulaSite
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueShape
import com.typewritermc.formula.values.checked
import com.typewritermc.formula.values.formulaSites
import com.typewritermc.formula.values.valuesOf
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.chainEvidence
import com.typewritermc.realm.authoring.holds
import com.typewritermc.types.toSkir
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What an edit wrote that the realm finishes: the [resources] it changed, whose names bind, what it [stated] its creator
 * left alone in a formula of them, which no text shows once two elements swapped names, and the links it has [drawn] and [removed].
 */
internal data class EditedContent(
    val resources: Set<ResourceId>,
    val stated: Map<ValueLocation, StoredFormula> = emptyMap(),
    val drawn: Collection<LinkProjection> = emptyList(),
    val removed: Collection<LinkProjection> = emptyList(),
)

/**
 * The realm owned writes that follow an accepted edit: [candidate] is the view the edit leaves, [changed] what it
 * changed. What finding them did on the graph is counted on [work].
 */
internal fun interface CommitRepairs {
    fun intents(
        saved: AuthoringView,
        candidate: AuthoringView,
        changed: EditedContent,
        work: GraphWork,
    ): List<EditIntent>
}

/** The binder over this store's graph, what fills in the links an edit has drawn, and what those say of inlets and outlets. */
internal fun AuthoringViewStore.commitRepairs(): CommitRepairs =
    CommitRepairs {
        saved,
        candidate,
        changed,
        work,
        ->
        repairIntents(saved, candidate, changed, work) +
            fillingIntents(candidate, changed.drawn, work) +
            pointIntents(saved, candidate, changed.drawn, changed.removed, work)
    }

/** A name as a formula looks it up: on its own, or behind the name of a [book]. */
internal data class LookedUp(
    val name: String,
    val book: String?,
) {
    fun at(at: ValueLocation): NameAt = NameAt(at, name, book)
}

private val NameAnswer.lookedUp: LookedUp get() = LookedUp(name, book)

/**
 * The names a formula saved at [resource] left without a target, as the check looked them up, whether exactly one thing
 * is offered for one that never had any, and what the check had to go by: [place] decides what chains bring along to it.
 */
internal data class Unbound(
    val names: Set<LookedUp>,
    val bindable: Boolean,
    val place: FormulaPlace,
)

/**
 * The formulas of each resource whose check on saved state left a name without a target, one row per resource root
 * that has any. Bindable means a commit that failed to bind left it, so the next commit binds it whatever it changes. A
 * deleted name is never bindable by itself: what scope offers for it may be just what its creator did not mean.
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
                site.at to
                    Unbound(
                        names =
                            names.flatMapTo(linkedSetOf()) {
                                listOfNotNull(
                                    it.lookedUp,
                                    it.member?.let { member ->
                                        LookedUp(member, it.name)
                                    },
                                )
                            },
                        bindable = names.any { it.meaning == NameMeaning.Unknown && it.binding != null },
                        place = site.place,
                    )
            }.toMap()
            .ifEmpty { null }
}

private fun NameMeaning.isUnbound(): Boolean = this is NameMeaning.Unknown || this is NameMeaning.Deleted

/** Why a formula is being bound. A candidate has one reason; edited wins over emptied. */
private sealed interface BindingReason {
    /** The source changed: a name in [kept] stays what it was, any other binds afresh, and a container name beats a provider. */
    data class Edited(
        val kept: KeptNames?,
    ) : BindingReason

    /** A name has no target on saved state, or in a new formula that came with others bound; only such names bind. */
    data object Broken : BindingReason

    /** A delete just emptied a reference: the formula is sealed to the text the creator last saw. */
    data class Emptied(
        val lastSeen: Displayed,
    ) : BindingReason
}

/**
 * Realm owned writes that follow a creator's edit; they never decide whether it is accepted. Candidates come from
 * what is already known: formulas the edit changed, created or emptied, and saved broken formulas for which one of their
 * unbound names means something else in [proposed]. A commit that touches no formula in a realm without broken
 * formulas forks nothing, parses nothing and runs no hook on a warm memo. Answers in [proposed] and binding read the
 * one fork at it, made on first need. When [proposed] is the view the commit installs, install merges that fork into
 * the live graph; when binding writes more, the commit installs a new view and the fork goes with [proposed]. Every
 * read is counted on [work].
 */
internal fun AuthoringViewStore.repairIntents(
    saved: AuthoringView,
    proposed: AuthoringView,
    changed: EditedContent,
    work: GraphWork,
): List<EditIntent> {
    val (edited, emptied, partlyBound) = touchedFormulas(saved, proposed, changed)
    val (lastSeen, offered) =
        pin(work).use { pinned ->
            with(pinned.reads) {
                val lastSeen = (edited + emptied).mapValues { (at, formula) -> formula?.displayed(at) }
                val broken =
                    (
                        brokenFormulas(
                            proposed,
                            work,
                        ) + partlyBound - lastSeen.keys
                    ).associateWith { saved.formulaAt(it)?.asStored() }
                lastSeen to (lastSeen + broken).mapValues { (at, seen) -> seen?.within(proposed)?.deletedOffers(at).orEmpty() }
            }
        }
    val candidates = offered.keys
    if (candidates.isEmpty()) return emptyList()
    val after = forkAt(proposed).pin(work)
    return candidates.mapNotNull { at ->
        val site = after.read(FormulasOf(at.resource)).firstOrNull { it.at == at }?.takeUnless { it.computedAtFunction }
        val reason =
            when (at) {
                in edited -> BindingReason.Edited(site?.keptFrom(edited[at], changed.stated[at], lastSeen[at], after, proposed))
                in emptied -> BindingReason.Emptied(checkNotNull(lastSeen[at]))
                else -> BindingReason.Broken
            }
        site
            ?.let { with(after) { it.bound(reason.startingFrom(it.formula, proposed), reason, offered.getValue(at)) } }
            ?.takeIf { it != site.formula }
            ?.let { wanted -> EditIntent.createSetValue(at = at, value = wanted.toDataValue(proposed.catalog, at.resource)) }
    }
}

/** What scope already offers for each name here that lost its target, so that only something new takes such a name. */
context(reads: RealmReads)
private fun Displayed.deletedOffers(at: ValueLocation): Map<LookedUp, Set<ResourceId>> =
    references
        .filter { it.target == null && it.output == null }
        .mapNotNull { readName(textAt(it.at)) }
        .map { LookedUp(it.text, it.book) }
        .distinct()
        .associateWith { reads.read(it.at(at)).orEmpty().toSet() }

/**
 * What the names of this edited formula keep of [old], its saved form: what the edit [stated], else what its creator saw as
 * [lastSeen], or with the names [proposed] has when they renamed something in the same edit. A name kept of what
 * [proposed] no longer has stays a deleted one.
 */
private fun FormulaSite.keptFrom(
    old: StoredFormula?,
    stated: StoredFormula?,
    lastSeen: Displayed?,
    after: RealmReads,
    proposed: AuthoringView,
): KeptNames? {
    if (old == null) return null
    if (stated != null) return keptNames(formula.source, listOf(stated.asStored().within(proposed)))
    val seen = listOfNotNull(with(after) { old.displayed(at) }, lastSeen, old.asStored())
    return keptNames(formula.source, seen.map { it.within(proposed) })
}

/** This text with each reference emptied whose target [view] no longer has. */
private fun Displayed.within(view: AuthoringView): Displayed {
    val gone = { reference: StoredReference -> reference.target?.toSkir()?.let(view.resources::containsKey) == false }
    return copy(references = references.map { if (gone(it)) it.copy(target = null) else it })
}

/**
 * What an edit did to the formulas of [changed]: those whose text it set, or stated anew, with their saved form where one was
 * there, and those a delete emptied, with theirs. The [partlyBound] ones are new where they are and say what
 * some of their names are, such as those of a copied resource, or one that moved to another link.
 */
private data class TouchedFormulas(
    val edited: Map<ValueLocation, StoredFormula?>,
    val emptied: Map<ValueLocation, StoredFormula>,
    val partlyBound: List<ValueLocation>,
)

private fun touchedFormulas(
    saved: AuthoringView,
    proposed: AuthoringView,
    changed: EditedContent,
): TouchedFormulas {
    val edited = linkedMapOf<ValueLocation, StoredFormula?>()
    val emptied = linkedMapOf<ValueLocation, StoredFormula>()
    val partlyBound = mutableListOf<ValueLocation>()
    changed.resources.forEach { id ->
        val record = proposed.resources[id] ?: return@forEach
        val before = saved.resources[id]
        val savedFormulas = before?.formulaSites(id, saved.catalog.checked).orEmpty().associate { it.at to it.formula }
        record.formulaSites(id, proposed.catalog.checked).forEach { site ->
            val old = savedFormulas[site.at]
            when {
                old == null && site.formula.references.isNotEmpty() -> partlyBound += site.at
                old == null -> edited[site.at] = null
                old.source != site.formula.source || site.at in changed.stated -> edited[site.at] = old
                site.formula.emptiedFrom(old) -> emptied[site.at] = old
            }
        }
    }
    return TouchedFormulas(edited, emptied, partlyBound)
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
        .filter { (at, unbound) -> unbound.bindable || !proposed.facts.holds(unbound.evidence(at), answers) }
        .map { it.key }
}

/** What decided on saved state that the formula at [at] could not bind these names. */
context(reads: RealmReads)
private fun Unbound.evidence(at: ValueLocation): List<CheckEvidence> =
    names.map { it.at(at).entry() } + chainEvidence(at.resource, place, valuesOf(reads).outputs(at.resource, place))

/** [source] as a commit stores it once a creator wrote it here: a name in [kept] stays what it was, any other binds afresh. */
context(reads: RealmReads)
internal fun FormulaSite.boundAs(
    source: String,
    kept: KeptNames?,
): StoredFormula = bound(StoredFormula(source), BindingReason.Edited(kept), emptyMap())

/**
 * The formula this site should hold where [reason] made binding start from [formula]. A deleted name takes only what scope
 * did not have for it before, as [offered] says.
 */
context(reads: RealmReads)
private fun FormulaSite.bound(
    formula: StoredFormula,
    reason: BindingReason,
    offered: Map<LookedUp, Set<ResourceId>>,
): StoredFormula {
    // One binding per round, earliest first, then a recheck: a name read before another can change what that one
    // means (a bound `when` subject turns `is Open` into a case), so later answers are only trusted after it binds.
    var current = formula
    repeat(current.source.length + 1) {
        val checked = checked(at, current)
        val round = checked.names.sortedBy { it.span.start }.fold(BindingRound(offered)) { round, answer -> round.after(answer, reason) }
        current = current.copy(references = round.references())
        if (round.next == null) return current
    }
    return current
}

/**
 * The formula binding starts from: no references for edited text, whose kept names bind in their turn like any other, the
 * saved ones for a broken formula, and the text last seen for an emptied one.
 */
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
            lastSeen.within(proposed).let { StoredFormula(it.text, it.references) }
        }
    }

/**
 * One binding round: the references kept as they are, and the one new binding it adds, if any. [offered] is what scope had
 * for each deleted name before this commit.
 */
private data class BindingRound(
    val offered: Map<LookedUp, Set<ResourceId>>,
    val kept: List<StoredReference> = emptyList(),
    val next: StoredReference? = null,
) {
    fun after(
        answer: NameAnswer,
        reason: BindingReason,
    ): BindingRound {
        val only = bindingFor(answer, reason)
        val open = next == null && only != null
        return when (val meaning = answer.meaning) {
            is NameMeaning.Resource -> {
                copy(kept = kept + StoredReference(answer.span, meaning.id))
            }

            is NameMeaning.Output -> {
                copy(
                    kept = kept + StoredReference(answer.span, meaning.name.producer, meaning.name.output, answer.key),
                )
            }

            // An emptied reference nothing new takes stays stored, reported once by ContentFindings.
            is NameMeaning.Deleted -> {
                afterDeletion(answer, meaning)
            }

            is NameMeaning.Unknown -> {
                if (open) copy(next = only) else this
            }

            is NameMeaning.Provider, is NameMeaning.CatalogType -> {
                if (open && reason is BindingReason.Edited) copy(next = only) else this
            }

            is NameMeaning.Local, is NameMeaning.Parameter, is NameMeaning.Case -> {
                this
            }
        }
    }

    private fun afterDeletion(
        answer: NameAnswer,
        meaning: NameMeaning.Deleted,
    ): BindingRound {
        val before = offered[answer.lookedUp]
        val replacement = answer.binding?.takeIf { before != null && it.target?.toSkir() !in before }
        if (next == null && replacement != null) return copy(next = replacement)
        return copy(kept = kept + StoredReference(answer.span, null, meaning.output, answer.key))
    }

    private fun bindingFor(
        answer: NameAnswer,
        reason: BindingReason,
    ): StoredReference? = (reason as? BindingReason.Edited)?.kept?.of(answer) ?: answer.binding

    fun references(): List<StoredReference> = (kept + listOfNotNull(next)).distinctBy { it.at to it.key }.sortedBy { it.at.start }
}
