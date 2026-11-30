package com.typewritermc.realm.edit

import com.typewritermc.authoring.Misfit
import com.typewritermc.authoring.id
import com.typewritermc.authoring.record
import com.typewritermc.authoring.root
import com.typewritermc.authoring.unavailableType
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.ProjectionResult
import com.typewritermc.realm.authoring.ResourceValueMapper
import com.typewritermc.realm.formula.isWithin
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.contentOwner
import com.typewritermc.types.catalog.misfiledDeclarations
import com.typewritermc.types.catalog.misfits
import com.typewritermc.types.catalog.namesDerivedKey
import com.typewritermc.types.record
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.kernel.v1.resource_id.ResourceId

/**
 * Validates an authored snapshot: misfiled declarations, values that stopped fitting their schema, and links that do
 * not project. Broken structure (owners, link counts, cycles, singletons) is never refused here; it is a content
 * finding that blocks publish ([com.typewritermc.realm.formula.StructureOf]). [catalog] reads the proposed state and
 * [savedCatalog] the saved one.
 */
internal class AuthoringSnapshotValidator(
    private val catalog: CheckedCatalog,
    private val savedCatalog: CheckedCatalog,
    private val contracts: List<RelationContract>,
    /** The view the change started from: what binds compute over a set of resources is read against it. */
    private val saved: AuthoringView,
) {
    /**
     * Validates the same affected graph boundary for replay and caller supplied working overlays. [before] holds the
     * resources the change started from, and [touching] the judged links with an affected end: only these can change,
     * so only their problems refuse a change.
     *
     * A value can stop fitting its schema through an edit on another resource or a new generation, so a record is
     * refused only for what this change made worse: its misfits now, less the ones it already had. The old record is
     * judged twice, under the saved catalog and under the proposed one with its own declarations as they were, so a
     * delete or retype elsewhere is tolerated however the change groups it, while a change whose own declarations make
     * its own value misfit is refused.
     */
    fun validate(
        before: Map<ResourceId, AuthoringRecord>,
        resources: Map<ResourceId, AuthoringRecord>,
        affected: Set<ResourceId>,
        touching: ProjectionResult,
        savedFit: (ResourceId) -> List<ValueProblem>,
    ): List<ValueProblem> {
        val problems = mutableListOf<ValueProblem>()
        resources.filterKeys { it in affected }.forEach { (id, record) ->
            problems += record.misfiledDeclarations(id)
            val old = before[id]
            val baseline =
                old
                    ?.let { previous ->
                        val ownAsBefore =
                            if (previous.types == record.types) {
                                catalog
                            } else {
                                val asBefore = resources + (id to record.copy(types = previous.types))
                                catalog.withContent(saved.staged(asBefore).content)
                            }
                        val alone = projectAlone(id, previous, resources, ownAsBefore)
                        previous.misfits(id, savedCatalog) { savedFit(id) } +
                            previous.misfits(id, ownAsBefore) { alone.fit.on(id) }
                    }.orEmpty()
                    .toSet()
            problems +=
                record
                    .misfits(id, catalog) { touching.fit.on(id) }
                    .withoutOwnBinds(id)
                    .filter { it.isNewAgainst(baseline) }
                    .map { it.problem }
        }
        problems += touching.problems
        return problems.distinct()
    }

    /** One record's own links judged over [resources] with that record put back as [record]. */
    private fun projectAlone(
        id: ResourceId,
        record: AuthoringRecord,
        resources: Map<ResourceId, AuthoringRecord>,
        catalog: CheckedCatalog,
    ): ProjectionResult {
        val state = resources + (id to record)
        return ResourceValueMapper.project(ResourceValueMapper.discover(mapOf(id to record)), state, contracts, catalog)
    }
}

/** The problems located on [resource]. */
private fun List<ValueProblem>.on(resource: ResourceId): List<ValueProblem> = filter { it.location.resource == resource }

/**
 * These misfits without the ones a type [owner]'s own binds compute causes: each misfit naming such a type, and whatever
 * sits under a value of it. That type is extension output, not a choice the write made, so its failure shows as a
 * finding on [owner] and blocks publish but never refuses the write. A bind that answers another resource's computed type
 * makes [owner]'s type fail with it, and that failure counts as [owner]'s own too, since only the other resource can fix it. A misfit naming another resource's computed type
 * stays, so a new use of it is refused like a use of any missing type, and one [owner] already had is not.
 */
private fun List<Misfit>.withoutOwnBinds(owner: ResourceId): List<Misfit> {
    val own = filter { misfit -> misfit.unavailableType?.let { it.namesDerivedKey() && it.contentOwner() == owner } == true }.toSet()
    // A use at the root names the type from the configuration, not a value, so nothing sits under it.
    val values = own.map { it.problem.location }.filter { it.path.segments.isNotEmpty() }
    return filterNot { misfit -> misfit in own || values.any { misfit.problem.location.isWithin(it) } }
}

/** The judged links of a whole state with an end in [affected], read from its [occurrences]: what a change to [affected] can touch. */
internal fun ProjectionResult.touching(
    occurrences: Collection<LinkOccurrence>,
    affected: Set<ResourceId>,
): ProjectionResult {
    val locations = occurrences.filter { it.source in affected || it.target.resource in affected }.mapTo(hashSetOf()) { it.id.location }
    return ProjectionResult(
        projections = projections.filter { it.first in affected || it.second in affected },
        problems = problems.filter { it.location in locations },
        fit = fit,
    )
}
