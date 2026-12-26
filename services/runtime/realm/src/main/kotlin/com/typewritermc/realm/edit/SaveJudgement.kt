package com.typewritermc.realm.edit

import com.typewritermc.authoring.Misfit
import com.typewritermc.authoring.edit.AuthoringMutationPlan
import com.typewritermc.authoring.edit.AuthoringMutationPlanner
import com.typewritermc.authoring.edit.LinkJudgement
import com.typewritermc.authoring.edit.Replay
import com.typewritermc.authoring.edit.WrittenRows
import com.typewritermc.authoring.edit.isWithin
import com.typewritermc.authoring.edit.projectionKey
import com.typewritermc.authoring.edit.sortedByKeyOnce
import com.typewritermc.authoring.of
import com.typewritermc.authoring.unavailableType
import com.typewritermc.formula.check.StoredFormula
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.values.changedValueRows
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.GraphOperation
import com.typewritermc.realm.authoring.LinkJudgements
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.derived
import com.typewritermc.realm.formula.BrokenContent
import com.typewritermc.realm.formula.MisfitsOf
import com.typewritermc.services.libs.utils.closeAll
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.misfiledDeclarations
import com.typewritermc.types.catalog.namesDerivedKey
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** What [propose] decided: the edit's problems, or the plan it saves and the view it makes. */
internal sealed interface Proposal {
    class Refused(
        val problems: List<ValueProblem>,
        /** The content elsewhere a reversal would break; an edit is never refused for it. */
        val reliedOn: List<ValueLocation> = emptyList(),
    ) : Proposal

    /** The plan and the proposed view, whose catalog lease the caller owns and closes when it does not install it. */
    class Accepted(
        val plan: AuthoringMutationPlan,
        val view: AuthoringView,
        /** What the edit said its creator left alone in each formula they changed. */
        val stated: Map<ValueLocation, StoredFormula>,
    ) : Proposal
}

/**
 * Replays [edit], then [repairs], on this saved view, and judges the result on a graph fork of it ([judgeSave]),
 * counting the graph work of both under [operation]. A refused proposal closes the view it made.
 */
internal fun AuthoringView.propose(
    edit: PreparedEdit,
    operation: GraphOperation,
    repairs: List<EditIntent> = emptyList(),
): Proposal = answers.counting(operation) { work -> judged(AuthoringMutationPlanner(this, work).replay(edit, repairs), work) }

/**
 * Judges the saved state with [reversed] put back and [repairs] replayed on it, as [propose] judges an edit. A reversal is
 * also refused when content it does not write breaks: what it takes away is relied on since.
 */
internal fun AuthoringView.propose(
    reversed: Reversal.Reversed,
    operation: GraphOperation,
    repairs: List<EditIntent> = emptyList(),
): Proposal =
    answers.counting(operation) { work ->
        judged(AuthoringMutationPlanner(this, work).replay(reversed.resources, reversed.removed, repairs), work, Elsewhere.REFUSES)
    }

private fun AuthoringView.judged(
    replay: Replay,
    work: GraphWork,
    elsewhere: Elsewhere = Elsewhere.REPORTS,
): Proposal {
    val replayed =
        when (replay) {
            is Replay.Refused -> return Proposal.Refused(replay.problems)
            is Replay.Replayed -> replay
        }
    val proposed = derived(replayed.resources, replayed.removed, catalog.retain())
    try {
        val judgement = judgeSave(this, proposed, replayed.resources, work, elsewhere)
        if (judgement.problems.isNotEmpty() || judgement.reliedOn.isNotEmpty()) {
            proposed.catalog.close()
            return Proposal.Refused(judgement.problems, judgement.reliedOn)
        }
        return Proposal.Accepted(
            AuthoringMutationPlan(replayed.resources, replayed.removed, judgement.relations, replayed.deletionReads),
            proposed,
            replayed.stated,
        )
    } catch (
        // Any failure releases the proposed view's catalog, and the caller still sees it.
        @Suppress("TooGenericExceptionCaught") failure: Throwable,
    ) {
        listOf(proposed.catalog).closeAll(failure)
        throw failure
    }
}

/** What a write does when it breaks content it did not write. */
internal enum class Elsewhere {
    /** The check reports it and blocks publish; the write is saved. */
    REPORTS,

    /** The write is refused. */
    REFUSES,
}

/** What a save changed in the realm's judgement: the new problems that refuse it, and how its relations changed. */
internal data class SaveJudgement(
    val problems: List<ValueProblem>,
    /** The links, values and formulas that broke without being written, when that refuses the write. */
    val reliedOn: List<ValueLocation>,
    val relations: RelationProjectionDelta,
)

/**
 * Judges the save that turns [before] into [after], where [changed] holds every record it wrote. Only the link verdicts
 * the save changed are read, as the change log of a fork of [after] lists them, so its cost follows the save and not the
 * realm.
 *
 * A save is refused only for a new problem in a row it wrote: a link problem or a value misfit at or under a value row of
 * [RecordValues][com.typewritermc.formula.values.RecordValues] that differs between the two records, whose code and
 * location no changed link had before. A link that stays broken the same way, a link broken elsewhere, and a verdict that
 * changed with no row of it written are content findings, which block publish but never refuse a save. A misfiled
 * declaration in a record it wrote refuses it too, used or not. Only a write that [Elsewhere.REFUSES] is told what broke
 * elsewhere, and only what it broke: content that was broken before does not count.
 */
internal fun judgeSave(
    before: AuthoringView,
    after: AuthoringView,
    changed: Map<ResourceId, AuthoringRecord>,
    work: GraphWork,
    elsewhere: Elsewhere = Elsewhere.REPORTS,
): SaveJudgement =
    before.answers.reading(before, work) { beforeReads ->
        // Settled before [after]'s fork is made: a fork starts from its base's settled verdicts, so an unsettled base
        // would log what the save never changed.
        beforeReads.changes(LinkJudgements, since = beforeReads.revision)
        if (elsewhere == Elsewhere.REFUSES) beforeReads.changes(BrokenContent, since = beforeReads.revision)
        after.answers.reading(after, work) { afterReads ->
            SaveJudge(before, after, changed, beforeReads, afterReads).judge(elsewhere)
        }
    }

private class SaveJudge(
    private val before: AuthoringView,
    private val after: AuthoringView,
    private val changed: Map<ResourceId, AuthoringRecord>,
    private val beforeReads: RealmReads,
    private val afterReads: RealmReads,
) {
    private val written = WrittenRows.of(before.resources::get, changed)

    private val contracts: Map<RelationId, RelationContract> =
        (before.catalog.relations + after.catalog.relations).associateBy(RelationContract::id)

    fun judge(elsewhere: Elsewhere): SaveJudgement {
        val keys = changedLinks()
        val earlier = keys.associateWith(::beforeRow)
        val later = keys.associateWith { afterReads.read(LinkJudgements.row(it)) }
        val known = earlier.values.mapNotNullTo(hashSetOf()) { it?.problem?.let { problem -> problem.code to problem.location } }
        val (linkProblems, brokenLinks) =
            later.values
                .mapNotNull { it?.problem }
                .filter { (it.code to it.location) !in known }
                .partition { isWritten(it.location) }
        val valueProblems =
            changed.keys.flatMap { id ->
                val baseline = if (before.resources[id] == null) emptySet() else beforeReads.read(MisfitsOf(id)).toSet()
                afterReads
                    .read(MisfitsOf(id))
                    .withoutOwnBinds(id)
                    .filter { isWritten(it.problem.location) && it.isNewAgainst(baseline) }
                    .map { it.problem }
            }
        val misfiled = changed.flatMap { (id, record) -> record.misfiledDeclarations(id) }
        val managed = with(afterReads) { after.facts.managedProblems(changed) }
        return SaveJudgement(
            problems = (misfiled + linkProblems + valueProblems + managed).distinct(),
            reliedOn =
                when (elsewhere) {
                    Elsewhere.REPORTS -> emptyList()
                    Elsewhere.REFUSES -> (brokenLinks.map { it.location } + brokenContent()).distinct()
                },
            relations = relations(keys, earlier, later),
        )
    }

    /** Where a value or a formula nobody wrote broke, through a declaration or a name it reads. */
    private fun brokenContent(): List<ValueLocation> {
        val rows =
            afterReads.changes(BrokenContent, since = afterReads.revision - 1).takeIf { before.answers.isCurrent(before) }
                ?: afterReads.read(BrokenContent.rows())
        return rows
            .flatMap { (root, now) ->
                if (now == null) return@flatMap emptyList()
                val was = beforeReads.read(BrokenContent.row(root))
                now.misfits.filter { it.isNewAgainst(was?.misfits.orEmpty()) }.map { it.problem.location } +
                    (now.formulas - was?.formulas.orEmpty())
            }.filterNot(::isWritten)
    }

    /**
     * The link verdicts that changed between [before] and [after]: what [after]'s fork logged, while [before] is the view
     * that fork was made from. A fork whose log ran past its bound names nothing; the save then changed more verdicts
     * than the log keeps, wherever they are, since a verdict can change through a third resource (a retyped target), so
     * every link of both views is read. Only that keeps the relation delta complete, which a commit persists.
     *
     * [after]'s fork is made from the live graph, so once a commit overtook [before] its log lists what differs from that
     * commit's view instead. Then every link at a changed or removed resource is read instead, a superset of the ones a
     * written row can hold, so the refusal is complete but the relation delta may not be. No commit persists such a
     * delta: admission judges on the live view under its lock, so only a preview judges an overtaken view.
     */
    private fun changedLinks(): Set<LinkOccurrenceId> {
        // Asked after the fork was made: a view that is current now was current when it was made.
        if (before.answers.isCurrent(before)) {
            return afterReads.changes(LinkJudgements, since = afterReads.revision - 1)?.keys
                ?: linksAt(before.resources.keys + after.resources.keys)
        }
        return linksAt(changed.keys + (before.resources.keys - after.resources.keys))
    }

    /** Every link held by or pointing at one of [resources], in [before] or in [after]. */
    private fun linksAt(resources: Set<ResourceId>): Set<LinkOccurrenceId> =
        resources.flatMapTo(linkedSetOf()) { resource ->
            listOf(before, after).flatMap { view -> view.linkSlice(resource).let { it.own + it.into } }.map { it.id }
        }

    private fun beforeRow(key: LinkOccurrenceId): LinkJudgement? =
        if (before.linkSlice(key.location.resource).ownById[key] == null) null else beforeReads.read(LinkJudgements.row(key))

    private fun isWritten(location: ValueLocation): Boolean = location in written

    /**
     * How the relations changed: the projections the changed verdicts dropped and gained. A two sided link projects from
     * both its occurrences, so a projection one changed verdict dropped stays while the other, unchanged, still projects it.
     */
    private fun relations(
        keys: Set<LinkOccurrenceId>,
        earlier: Map<LinkOccurrenceId, LinkJudgement?>,
        later: Map<LinkOccurrenceId, LinkJudgement?>,
    ): RelationProjectionDelta {
        val was = earlier.values.mapNotNullTo(hashSetOf()) { it?.projection }
        val now = later.values.mapNotNullTo(hashSetOf()) { it?.projection }
        val kept = (was + now).filterTo(hashSetOf()) { projection -> projectedElsewhere(projection, keys) }
        return RelationProjectionDelta(
            removals = (was - now - kept).sortedByKeyOnce(::projectionKey),
            created = (now - was - kept).sortedByKeyOnce(::projectionKey),
        )
    }

    /** Whether an occurrence of [projection] outside [keys], whose verdict the save left as it was, projects it. */
    private fun projectedElsewhere(
        projection: LinkProjection,
        keys: Set<LinkOccurrenceId>,
    ): Boolean {
        val contract = contracts[projection.contract] ?: return false
        val ends =
            listOfNotNull(
                projection.firstLocation?.let {
                    LinkOccurrenceId(
                        endpoint = contract.first.id,
                        location = ValueLocation.of(projection.first, it),
                    )
                },
                projection.secondLocation?.let {
                    LinkOccurrenceId(
                        endpoint = contract.second.id,
                        location = ValueLocation.of(projection.second, it),
                    )
                },
            )
        return ends.any { it !in keys && afterReads.read(LinkJudgements.row(it))?.projection == projection }
    }
}

/**
 * These misfits without the ones a type [owner]'s own binds compute causes: each misfit naming such a type, and whatever
 * sits under a value of it. That type is extension output, not a choice the write made, so its failure shows as a
 * finding on [owner] and blocks publish but never refuses the write. A bind that answers another resource's computed type
 * makes [owner]'s type fail with it, and that failure counts as [owner]'s own too, since only the other resource can fix
 * it. A misfit naming another resource's computed type stays, so a new use of it is refused like a use of any missing
 * type, and one [owner] already had is not.
 */
private fun List<Misfit>.withoutOwnBinds(owner: ResourceId): List<Misfit> {
    val own = filter { misfit -> misfit.unavailableType?.let { it.namesDerivedKey() && it.contentOwner() == owner } == true }.toSet()
    // A use at the root names the type from the configuration, not a value, so nothing sits under it.
    val values = own.map { it.problem.location }.filter { it.path.segments.isNotEmpty() }
    return filterNot { misfit -> misfit in own || values.any { misfit.problem.location.isWithin(it) } }
}
