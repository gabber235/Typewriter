@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.operation

import com.typewritermc.authoring.DefaultInitializationRuntime
import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.authoring.authoredTypeAt
import com.typewritermc.authoring.boundCollectionPath
import com.typewritermc.authoring.edit.CounterpartBinding
import com.typewritermc.authoring.edit.ResourceValueMapper
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.authoring.of
import com.typewritermc.authoring.record
import com.typewritermc.authoring.text
import com.typewritermc.checking.InputIdentity
import com.typewritermc.operations.OperationPreparation
import com.typewritermc.operations.PreparationChoices
import com.typewritermc.realm.authoring.RelationReads
import com.typewritermc.realm.authoring.unfilled
import com.typewritermc.types.catalog.Resolution
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring.ConnectIntent
import skirout.editor.v1.authoring.CounterpartChoice
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.catalog.PreparationTarget
import skirout.editor.v1.catalog.PreparedContent
import skirout.editor.v1.catalog.RelationDeletePolicy
import skirout.editor.v1.catalog.ValuePreparationRequest
import skirout.editor.v1.resource_operations.PreparationChoice
import skirout.editor.v1.resource_operations.PreparationChoiceId
import skirout.editor.v1.resource_operations.PreparationCounterpartOption
import skirout.editor.v1.resource_operations.PreparationSourceOption
import skirout.editor.v1.type_catalog.ItemId
import skirout.editor.v1.type_catalog.LinkTarget
import skirout.editor.v1.type_catalog.PathSegment
import skirout.editor.v1.type_catalog.ResolvedRepresentation
import skirout.editor.v1.type_catalog.TypeSelection
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** Prepares ownership transfers and links through the same session used by menus and drops. */
internal class OperationRelationPreparation(
    private val relations: RelationReads,
) {
    /**
     * Transfers ownership of [subjects] to [destination] through the ownership each holds today, and returns the
     * subjects that changed owner. Subjects already owned by the destination are left as they are. A subject with an
     * inverse field is relinked from that field; a subject without one is released by its old owner and taken into
     * one of the destination's own owning slots.
     */
    context(operation: OperationPreparation)
    suspend fun move(
        subjects: List<ResourceId>,
        destination: ResourceId,
    ): List<ResourceId> {
        val inverse = mutableListOf<LinkOccurrence>()
        val ownerSide = mutableListOf<Pair<LinkOccurrence, LinkOccurrence>>()
        val moved = mutableListOf<ResourceId>()
        subjects.forEach { subject ->
            val membership =
                requireNotNull(relations.ownership(subject, operation.invocation.origin)) {
                    if (relations.owners(subject).size > 1) {
                        "The resource has more than one owner; remove all but one before moving it."
                    } else {
                        "The resource has no single owner occurrence to move it from."
                    }
                }
            // A membership the subject holds is its own field, which names the owner.
            val owner = if (membership.source == subject) membership.target.resource else membership.source
            if (owner == destination) return@forEach
            val sources = relations.ownerSources(subject, membership, destination, operation.identities::item)
            require(sources.isNotEmpty()) { "The destination does not accept this resource" }
            val source =
                sources.singleOrNull() ?: operation.choices.require(
                    sourceChoice("owner-source:${subject.value}:${destination.value}", "Choose owning reference", sources),
                )
            relations.observe(source)
            moved += subject
            if (source.source == subject) inverse += source else ownerSide += membership to source
        }
        assignCounterparts(inverse, destination, operation.choices).forEach { operation.connect(it) }
        ownerSide.forEach { (membership, source) ->
            val subject = membership.target.resource
            operation.disconnect(membership.id)
            operation.connect(
                ConnectIntent(
                    source = source,
                    target = subject,
                    counterpart = counterpartFor(source, subject, operation.choices),
                    inlet = source.target.inlet,
                ),
            )
        }
        return moved
    }

    /** Links each of [subjects] with [target], the dragged side first. Already linked subjects are left unchanged. */
    context(operation: OperationPreparation)
    suspend fun link(
        subjects: List<ResourceId>,
        target: ResourceId,
    ) {
        val additions =
            subjects.mapNotNull { subject ->
                val candidates = relations.linkSources(subject, target, operation.identities::item)
                require(candidates.isNotEmpty()) { "The resource has no compatible reference to the target" }
                if (candidates.any { relations.links[it.id] == it }) return@mapNotNull null
                val selected =
                    if (candidates.size == 1) {
                        candidates.single()
                    } else {
                        operation.choices.require(
                            sourceChoice("link-source:${subject.value}:${target.value}", "Choose source reference", candidates),
                        )
                    }
                relations.observe(selected)
                selected
            }
        // Each linked resource offers its own counterpart slots, so assignments are independent per linked resource.
        additions
            .groupBy { it.target.resource }
            .flatMap { (linked, sources) -> assignCounterparts(sources, linked, operation.choices) }
            .forEach { operation.connect(it) }
    }

    /**
     * Removes every non owning link between each of [subjects] and [target], whichever side holds it. A link that goes
     * with its target when that is deleted takes the item that stores it along here too.
     */
    context(operation: OperationPreparation)
    suspend fun unlink(
        subjects: List<ResourceId>,
        target: ResourceId,
    ) {
        subjects.forEach { subject ->
            relations.linksBetween(subject, target).forEach { occurrence ->
                // Disconnecting one side also clears its inverse, which then no longer appears among the links.
                if (relations.links[occurrence.id] != occurrence) return@forEach
                relations.observe(occurrence)
                when (val stored = occurrence.itemThatGoesWithIt()) {
                    null -> operation.disconnect(occurrence.id)
                    else -> operation.remove(boundCollectionPath(stored.list), stored.item)
                }
            }
        }
    }

    private class StoredItem(
        val list: ValueLocation,
        val item: ItemId,
    )

    /** The innermost item that stores this link, when its relation removes that with the link. */
    private fun LinkOccurrence.itemThatGoesWithIt(): StoredItem? {
        val relation = relations.contract(id.endpoint)
        val opposite = if (relation.first.id == id.endpoint) relation.second else relation.first
        if (opposite.onDelete != RelationDeletePolicy.REMOVE_ITEM) return null
        val segments = id.location.path.segments
        val at = segments.indexOfLast { it is PathSegment.ItemWrapper }
        val item = segments.getOrNull(at) as? PathSegment.ItemWrapper ?: return null
        return StoredItem(id.location.copy(path = ValuePath(segments = segments.take(at))), item.value.id)
    }

    internal fun counterpartFor(
        source: LinkOccurrence,
        target: ResourceId,
        answers: PreparationChoices,
    ): CounterpartChoice? {
        val candidates = counterpartCandidates(source, target)
        if (candidates.size == 1) return candidates.single()
        return answers.require(counterpartChoice(source, target, candidates.filterNotNull()))
    }

    private fun assignCounterparts(
        sources: List<LinkOccurrence>,
        target: ResourceId,
        answers: PreparationChoices,
    ): List<ConnectIntent> {
        val candidates = sources.map { counterpartCandidates(it, target) }

        fun slot(choice: CounterpartChoice?): LinkOccurrenceId? = (choice as? CounterpartChoice.ExistingWrapper)?.value?.id
        var attempts = 0

        fun feasible(
            index: Int,
            reserved: Set<LinkOccurrenceId>,
        ): Boolean {
            require(++attempts <= 100_000) { "The counterpart assignment exceeds the operation planning budget" }
            if (index == sources.size) return true
            return candidates[index].any { choice ->
                val key = slot(choice)
                (key == null || key !in reserved) && feasible(index + 1, if (key == null) reserved else reserved + key)
            }
        }
        require(feasible(0, emptySet())) { "The destination cannot accept the complete resource selection" }
        val reserved = mutableSetOf<LinkOccurrenceId>()
        return sources.mapIndexed { index, source ->
            val valid =
                candidates[index].filter { candidate ->
                    val key = slot(candidate)
                    (key == null || key !in reserved) && feasible(index + 1, if (key == null) reserved else reserved + key)
                }
            val choice =
                if (valid.size == 1) {
                    valid.single()
                } else {
                    answers.require(counterpartChoice(source, target, valid.filterNotNull()))
                }
            slot(choice)?.let(reserved::add)
            ConnectIntent(source = source, target = target, counterpart = choice, inlet = source.target.inlet)
        }
    }

    private fun counterpartCandidates(
        source: LinkOccurrence,
        target: ResourceId,
    ): List<CounterpartChoice?> {
        val catalog = relations.catalog
        val relation = relations.contract(source.id.endpoint)
        val opposite = if (relation.first.id == source.id.endpoint) relation.second.id else relation.first.id
        val record = relations.resources[target] ?: error("The relation destination is unavailable")
        // Which slots can hold the counterpart follows the destination's type; whether each is free follows its value.
        relations.observeForm(target)
        val binding = ResourceValueMapper.counterpartBinding(opposite, target, record, catalog.checked)
        if (binding is CounterpartBinding.Missing) return listOf(null)
        if (binding is CounterpartBinding.Collection) return listOf(null)
        val locations =
            when (binding) {
                is CounterpartBinding.Scalar -> listOf(binding.location)
                else -> ResourceValueMapper.declaredLocations(opposite, target, record, catalog.checked)
            }
        val current = relations.links
        val candidates: MutableList<CounterpartChoice> =
            locations
                .filter { at ->
                    relations.reads.observeInput(InputIdentity.Value(at))
                    val old = current[LinkOccurrenceId(endpoint = opposite, location = at)]
                    (old?.target?.resource == source.source && old.target.opposite == source.id.location.path) ||
                        record.valueAt(at.path)?.unfilled() != false
                }.mapTo(mutableListOf()) { at ->
                    CounterpartChoice.ExistingWrapper(
                        LinkOccurrence(
                            id = LinkOccurrenceId(endpoint = opposite, location = at),
                            source = target,
                            target = LinkTarget(resource = source.source, opposite = source.id.location.path, inlet = null),
                        ),
                    )
                }
        if (binding is CounterpartBinding.ExplicitChoice) {
            val evidence = ResourceValueMapper.declaredEvidence(opposite, target, record, catalog.checked)
            evidence.memberships.forEach { containing ->
                relations.reads.observeInput(InputIdentity.Membership(containing))
                val collectionType = record.authoredTypeAt(containing.resource, containing.path, catalog.checked) ?: return@forEach
                val checked = catalog.checked.resolve(collectionType) as? Resolution.Ready ?: return@forEach
                val sequence = checked.value.schema.representation as? ResolvedRepresentation.SequenceWrapper ?: return@forEach
                val itemType = sequence.value.item as? TypeUse.NamedWrapper ?: return@forEach
                val itemSchema = catalog.checked.resolve(itemType) as? Resolution.Ready ?: return@forEach
                if (itemSchema.value.schema.representation !is ResolvedRepresentation.RecordWrapper) return@forEach
                val prepared =
                    DefaultInitializationRuntime(catalog.checked, catalog.nativeBindings).prepareNow(
                        ValuePreparationRequest(
                            catalog = catalog.generation,
                            target = PreparationTarget.RecordWrapper(TypeSelection.of(itemType.value)),
                            suppliedValue = null,
                        ),
                    )
                val materialized = (prepared.content as? PreparedContent.RecordWrapper)?.record ?: return@forEach
                if (ResourceValueMapper.declaredLocations(opposite, target, materialized, catalog.checked).size == 1) {
                    candidates += CounterpartChoice.createNew(containing = containing, prepared = prepared)
                }
            }
        }
        require(candidates.isNotEmpty()) { "No compatible inverse counterpart has capacity" }
        return candidates
    }
}

/** A choice among [candidates] for the reference that holds a link; each option is labelled by its value path. */
private fun sourceChoice(
    id: String,
    label: String,
    candidates: List<LinkOccurrence>,
): PreparationChoice.Source =
    PreparationChoice.Source(
        choiceId = PreparationChoiceId(value = id),
        label = label,
        candidates = candidates.map { PreparationSourceOption(label = it.id.location.path.text, occurrence = it) },
    )

/** A choice among [candidates] for the inverse of [source] on [target]: an existing slot or a new record. */
private fun counterpartChoice(
    source: LinkOccurrence,
    target: ResourceId,
    candidates: List<CounterpartChoice>,
): PreparationChoice.Counterpart =
    PreparationChoice.Counterpart(
        choiceId = PreparationChoiceId(value = "counterpart:${LinkOccurrenceId.serializer.toJsonCode(source.id)}:${target.value}"),
        label = "Choose inverse counterpart",
        source = source,
        candidates = candidates.map { PreparationCounterpartOption(label = it.optionLabel, counterpart = it) },
    )

private val CounterpartChoice.optionLabel: String
    get() =
        when (this) {
            is CounterpartChoice.ExistingWrapper -> value.id.location.path.text
            is CounterpartChoice.NewWrapper -> "Create in ${value.containing.path.text}"
            else -> unknownVariant(this)
        }
