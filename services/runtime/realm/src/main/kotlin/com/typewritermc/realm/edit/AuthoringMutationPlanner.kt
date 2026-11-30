package com.typewritermc.realm.edit

import com.typewritermc.authoring.id
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.record
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.LinkSlice
import com.typewritermc.realm.authoring.ProjectionResult
import com.typewritermc.realm.authoring.ResourceValueMapper
import com.typewritermc.realm.authoring.after
import com.typewritermc.realm.authoring.sortedByKeyOnce
import com.typewritermc.realm.authoring.valueAt
import com.typewritermc.realm.formula.withRealmReferences
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.misfiledDeclarations
import com.typewritermc.types.catalog.withoutUnreachableTypes
import com.typewritermc.types.endpoint
import com.typewritermc.types.items
import com.typewritermc.types.named
import com.typewritermc.types.payload
import com.typewritermc.types.record
import com.typewritermc.types.toResourceId
import com.typewritermc.types.toSkir
import com.typewritermc.types.unknownVariant
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.EndpointSlot
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.catalog.RelationDeletePolicy
import skirout.editor.v1.diagnostic.ValueProblem
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** What replaying an edit on a saved view gives: the records it changed and the resources it removed, or why it cannot apply. */
internal sealed interface Replay {
    data class Refused(
        val problems: List<ValueProblem>,
    ) : Replay

    data class Replayed(
        /** Every record the edit changed, with what it changed to. */
        val resources: Map<ResourceId, AuthoringRecord>,
        val removed: Set<ResourceId>,
        /** The links each deletion read, which decide what it cascades to or is restricted by. */
        val deletionReads: Set<LinksRead>,
    ) : Replay
}

/**
 * Replays authored intents on a saved view, the edit's own rules only: an intent that cannot apply, a misfiled
 * declaration, a deletion a relation restricts.
 *
 * Relation values remain canonical: writes synchronize inverse occurrences. Consecutive deletions form one deletion
 * request so cascade, restrict, and clear policies see the complete selection, which reads only the links at the
 * resources it deletes. Whether the result fits the catalog is judged on a graph fork of it ([propose]), never here.
 * Broken structure (more or fewer owners than one, link counts past an endpoint's cardinality, cycles, a missing or
 * second realm root or section) is never refused: it is a content finding that blocks publish, so fixing structure may
 * pass through a state more broken than the one it started from. Expectation comparison and persistence belong to
 * [RealmAuthoringOwner], outside this pure planner.
 */
internal class AuthoringMutationPlanner(
    private val saved: AuthoringView,
) {
    /** The saved state's catalog: the code catalog plus what the saved resources declare. */
    private val catalog: CheckedCatalog get() = saved.catalog.checked
    private val contracts: List<RelationContract> get() = saved.catalog.relations

    /** What every deletion replayed so far read; see [recordDeletionReads]. */
    private val deletionReads = linkedSetOf<LinksRead>()

    /**
     * Replays [edit], then [repairs]: realm owned writes that follow it. What a client sent for formula references is
     * normalized away between the two, and declarations nothing a changed record stores reaches any more are dropped.
     */
    fun replay(
        edit: PreparedEdit,
        repairs: List<EditIntent> = emptyList(),
    ): Replay {
        val latestResources = saved.resources
        val resources = latestResources.toMutableMap()
        val removed = linkedSetOf<ResourceId>()
        val problems = replayStaged(resources, removed, edit).toMutableList()
        if (problems.isNotEmpty()) return Replay.Refused(problems)
        normalize(resources, latestResources)
        if (repairs.isNotEmpty()) {
            problems += replayStaged(resources, removed, edit.copy(expectations = emptyList(), intents = repairs))
            if (problems.isNotEmpty()) return Replay.Refused(problems)
        }
        // A misfiled declaration is refused even when unused, so it is judged before unused ones are dropped.
        problems +=
            resources.filter { (id, record) -> latestResources[id] != record }.flatMap { (id, record) -> record.misfiledDeclarations(id) }
        if (problems.isNotEmpty()) return Replay.Refused(problems)
        dropUnreachableTypes(resources, latestResources)
        return Replay.Replayed(resources.filter { (id, value) -> latestResources[id] != value }, removed, deletionReads.toSet())
    }

    /**
     * What the realm owns in a record: formula references. [plan] applies it after replay, and the planning session
     * compares against it. A saved record is already normalized, and replay rewrites any record whose reference
     * target it removed, so an untouched record is skipped.
     */
    fun normalize(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        saved: Map<ResourceId, AuthoringRecord>,
    ) {
        val removed = saved.keys - resources.keys
        resources.replaceAll { id, record ->
            if (record === saved[id]) record else record.withRealmReferences(saved[id], removed, resources::containsKey)
        }
    }

    /** Applies ordered mutations to a request owned graph without rebuilding global projections. */
    fun replayStaged(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        removed: MutableSet<ResourceId>,
        edit: PreparedEdit,
    ): List<ValueProblem> {
        val problems = mutableListOf<ValueProblem>()
        var deletionRunEnd = 0
        val batchIdentity by lazy(LazyThreadSafetyMode.NONE) { canonicalPreparedIntentDigest(edit) }

        edit.intents.forEachIndexed { index, intent ->
            if (problems.isNotEmpty()) return@forEachIndexed
            if (index < deletionRunEnd) return@forEachIndexed
            // An overlay caches what it reaches, and any intent can change what a content type means, so each intent reads a fresh one.
            val catalog = this.catalog.withContent(saved.staged(resources).content)
            val relations = RelationValueSynchronizer(catalog, contracts)
            when (intent) {
                is EditIntent.CreateResourceWrapper -> {
                    create(resources, removed, intent, problems)
                }

                is EditIntent.DeleteResourceWrapper -> {
                    val requested = linkedSetOf<ResourceId>()
                    deletionRunEnd = index
                    while (deletionRunEnd < edit.intents.size) {
                        val deleting = edit.intents[deletionRunEnd] as? EditIntent.DeleteResourceWrapper ?: break
                        requested += deleting.value.id
                        deletionRunEnd++
                    }
                    delete(resources, removed, requested, catalog, relations, problems)
                }

                is EditIntent.SetValueWrapper -> {
                    val before = resourceLinks(resources, intent.value.at)
                    update(resources, intent.value.at, intent.value.value, problems)
                    relations.synchronizeValueMutation(before, resources, intent.value.at, ItemSeed(batchIdentity, index), problems)
                }

                // An insert or a remove changes its item alone, so only the item's links are synchronized.
                is EditIntent.InsertWrapper -> {
                    val item = intent.value.at.item(intent.value.item.id)
                    val before = resourceLinks(resources, item)
                    insert(resources, intent, catalog, problems)
                    relations.synchronizeValueMutation(before, resources, item, ItemSeed(batchIdentity, index), problems)
                }

                is EditIntent.RemoveWrapper -> {
                    val item = intent.value.at.item(intent.value.item)
                    val before = resourceLinks(resources, item)
                    remove(resources, intent, problems)
                    relations.synchronizeValueMutation(before, resources, item, ItemSeed(batchIdentity, index), problems)
                }

                is EditIntent.MoveWrapper -> {
                    move(resources, intent, problems)
                }

                is EditIntent.ConnectRelationWrapper -> {
                    relations.connect(resources, intent, ItemSeed(batchIdentity, index), problems)
                }

                is EditIntent.DisconnectRelationWrapper -> {
                    relations.disconnect(resources, intent.value, problems)
                }

                is EditIntent.RetagWrapper -> {
                    retag(resources, intent, problems)
                }

                is EditIntent.ConfigureResourceWrapper -> {
                    configureResource(resources, intent, problems)
                }

                is EditIntent.SetTypesWrapper -> {
                    setTypes(resources, intent, problems)
                }

                else -> {
                    unknownVariant(intent)
                }
            }
        }
        return problems
    }

    private fun create(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        removed: MutableSet<ResourceId>,
        intent: EditIntent.CreateResourceWrapper,
        problems: MutableList<ValueProblem>,
    ) {
        if (intent.value.id in resources) {
            problems += problem(intent.value.id, "resource_already_exists")
            return
        }
        resources[intent.value.id] = intent.value.record
        removed -= intent.value.id
    }

    private fun delete(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        removed: MutableSet<ResourceId>,
        requested: Set<ResourceId>,
        catalog: CheckedCatalog,
        relations: RelationValueSynchronizer,
        problems: MutableList<ValueProblem>,
    ) {
        val missing = requested.filter { it !in resources && it !in removed }
        if (missing.isNotEmpty()) {
            problems += missing.map { problem(it, "resource_missing") }
            return
        }
        // Only links that project take part: a broken link neither cascades nor needs clearing, and it is no reason to refuse.
        val links = StagedLinks(saved, resources)
        val byRelation = contracts.associateBy(RelationContract::id)
        val deleting = linkedSetOf<ResourceId>()
        val reached = linkedSetOf<LinkProjection>()
        val pending = ArrayDeque<ResourceId>().also { it.addAll(requested.filter(resources::containsKey)) }
        while (pending.isNotEmpty()) {
            val current = pending.removeFirst()
            if (!deleting.add(current)) continue
            recordDeletionReads(current)
            ResourceValueMapper.project(links.at(current), resources, contracts, catalog).projections.forEach { link ->
                reached += link
                val contract = byRelation.getValue(link.contract)
                val endpoint = if (link.first == current) contract.first else contract.second
                if (endpoint.onDelete == RelationDeletePolicy.CASCADE) {
                    pending += if (link.first == current) link.second else link.first
                }
            }
        }
        reached
            .filter { (it.first in deleting) xor (it.second in deleting) }
            .forEach { link ->
                val current = if (link.first in deleting) link.first else link.second
                val contract = byRelation.getValue(link.contract)
                val endpoint = if (link.first == current) contract.first else contract.second
                when (endpoint.onDelete) {
                    RelationDeletePolicy.RESTRICT -> problems += problem(current, "relation_restricts_deletion")
                    RelationDeletePolicy.CASCADE -> error("Cascade closure is incomplete.")
                    RelationDeletePolicy.CLEAR -> relations.clearCounterpart(resources, current, link, problems)
                    else -> unknownVariant(endpoint.onDelete)
                }
            }
        if (problems.isNotEmpty()) return
        deleting.forEach { resource ->
            resources.remove(resource)
            removed += resource
        }
    }

    /**
     * Records the links at [resource] whose delete policy changes what deleting it does: a link that cascades the delete
     * on, or one that restricts it. A cleared link changes only its counterpart, which the relation delta guards.
     */
    private fun recordDeletionReads(resource: ResourceId) {
        val deciding = setOf(RelationDeletePolicy.CASCADE, RelationDeletePolicy.RESTRICT)
        contracts.forEach { contract ->
            if (contract.first.onDelete in deciding) deletionReads += LinksRead(resource, contract.id, TraversalDirection.FORWARD)
            if (contract.second.onDelete in deciding) deletionReads += LinksRead(resource, contract.id, TraversalDirection.REVERSE)
        }
    }

    private fun move(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        intent: EditIntent.MoveWrapper,
        problems: MutableList<ValueProblem>,
    ) {
        if (intent.value.item == intent.value.after) {
            problems += ValueProblem(location = intent.value.at, code = "item_cannot_follow_itself")
            return
        }
        val current = resources[intent.value.at.resource]?.valueAt(intent.value.at.path)
        if (current == null) {
            problems += ValueProblem(location = intent.value.at, code = "item_missing")
            return
        }
        val items = current.itemsOrNull()
        val moving = items?.singleOrNull { it.id == intent.value.item }
        if (items == null || moving == null) {
            problems += ValueProblem(location = intent.value.at, code = "item_missing")
            return
        }
        val without = items.filterNot { it.id == intent.value.item }
        val index = insertionIndex(without, intent.value.after)
        if (index == null) {
            problems += ValueProblem(location = intent.value.at, code = "anchor_missing")
            return
        }
        val next = without.toMutableList().also { it.add(index, moving) }
        update(resources, intent.value.at, current.withItems(next), problems)
    }

    private fun retag(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        intent: EditIntent.RetagWrapper,
        problems: MutableList<ValueProblem>,
    ) {
        val record = resources[intent.value.at.resource]
        if (record == null) {
            problems += ValueProblem(location = intent.value.at, code = "resource_missing")
            return
        }
        if (intent.value.at.path.segments
                .isEmpty()
        ) {
            problems += ValueProblem(location = intent.value.at, code = "resource_configuration_requires_preview")
            return
        }
        val current = record.valueAt(intent.value.at.path) as? DataValue.NamedWrapper
        if (current == null) {
            problems += ValueProblem(location = intent.value.at, code = "expected_named")
            return
        }
        update(resources, intent.value.at, DataValue.named(intent.value.type, current.payload), problems)
    }

    private fun configureResource(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        intent: EditIntent.ConfigureResourceWrapper,
        problems: MutableList<ValueProblem>,
    ) {
        val location = ValueLocation.of(intent.value.resource)
        val record = resources[intent.value.resource]
        if (record == null) {
            problems += ValueProblem(location = location, code = "resource_missing")
            return
        }
        if (record.configuration.definition != intent.value.configuration.definition) {
            problems += ValueProblem(location = location, code = "type_argument_definition_changed")
            return
        }
        resources[intent.value.resource] = record.copy(configuration = intent.value.configuration)
    }

    private fun setTypes(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        intent: EditIntent.SetTypesWrapper,
        problems: MutableList<ValueProblem>,
    ) {
        val record = resources[intent.value.resource]
        if (record == null) {
            problems += problem(intent.value.resource, "resource_missing")
            return
        }
        resources[intent.value.resource] = record.copy(types = intent.value.types)
    }

    /** A declaration nothing a changed record stores reaches any more goes in the same commit. */
    private fun dropUnreachableTypes(
        resources: MutableMap<ResourceId, AuthoringRecord>,
        latest: Map<ResourceId, AuthoringRecord>,
    ) {
        resources.entries.forEach { entry ->
            if (latest[entry.key] != entry.value) entry.setValue(entry.value.withoutUnreachableTypes())
        }
    }
}

/**
 * The links at resources of a staged state that started as [saved]. A resource's own links come from its staged record;
 * the links into it from [saved]'s slice, less those of holders the staged state changed, plus what those holders hold
 * now. Only a resource's slice and the changed records are read, never the whole realm.
 */
private class StagedLinks(
    private val saved: AuthoringView,
    private val resources: Map<ResourceId, AuthoringRecord>,
) {
    /** The holders whose staged record is not the saved one, each with the occurrences it holds now. */
    private val changedHolders: Map<ResourceId, List<LinkOccurrence>> by lazy {
        resources
            .filter { (id, record) -> saved.resources[id] !== record }
            .mapValues { (id, record) -> ResourceValueMapper.discover(mapOf(id to record)) }
    }

    /** Every link held by [resource] or targeting it in the staged state. */
    fun at(resource: ResourceId): List<LinkOccurrence> {
        val own = changedHolders[resource] ?: resources[resource]?.let { saved.linkSlice(resource).own }.orEmpty()
        val into =
            saved.linkSlice(resource).into.filter { it.source in resources && it.source !in changedHolders } +
                changedHolders.values.flatMap { held -> held.filter { it.target.resource == resource } }
        return (own + into).distinctBy { it.id }
    }
}
