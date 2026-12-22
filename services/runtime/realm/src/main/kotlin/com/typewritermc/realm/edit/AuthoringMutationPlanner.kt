package com.typewritermc.realm.edit

import com.typewritermc.authoring.id
import com.typewritermc.authoring.item
import com.typewritermc.authoring.of
import com.typewritermc.authoring.payload
import com.typewritermc.authoring.record
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.judgementsAt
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
 * What the realm owns in a record: formula references. Replay applies it, and the planning session compares against
 * it. A saved record is already normalized, and replay rewrites any record whose reference target it removed, so an
 * untouched record is skipped.
 */
internal fun normalize(
    resources: MutableMap<ResourceId, AuthoringRecord>,
    saved: Map<ResourceId, AuthoringRecord>,
) {
    val removed = saved.keys - resources.keys
    resources.replaceAll { id, record ->
        if (record === saved[id]) record else record.withRealmReferences(saved[id], removed, resources::containsKey)
    }
}

/**
 * Replays authored intents on a saved view, the edit's own rules only: an intent that cannot apply, a deletion a
 * relation restricts.
 *
 * Relation values remain canonical: writes synchronize inverse occurrences. Consecutive deletions form one deletion
 * request so cascade, restrict, and clear policies see the complete selection, which reads only the links at the
 * resources it deletes. Whether the result fits the catalog is judged on a graph fork of it ([propose]), never here.
 * Broken structure (more or fewer owners than one, link counts past an endpoint's cardinality, cycles, a missing or
 * second realm root or section) is never refused: it is a content finding that blocks publish, so fixing structure may
 * pass through a state more broken than the one it started from. Expectation comparison and persistence belong to
 * [RealmAuthoringOwner], outside this planner. Replay reads the realm's graph only where a deletion decides what it
 * cascades through or is restricted by, which it reads from the graph's link judgement of the staged state.
 */
internal class AuthoringMutationPlanner(
    private val saved: AuthoringView,
    private val work: GraphWork,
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
        val staged = StagedRecords(saved)
        val removed = linkedSetOf<ResourceId>()
        val problems = replayStaged(staged, removed, edit).toMutableList()
        if (problems.isNotEmpty()) return Replay.Refused(problems)
        val emptied = emptiedManagedSets(edit.intents, staged.records)
        if (emptied.isNotEmpty()) {
            delete(staged, removed, emptied, RelationValueSynchronizer(staged.view.catalog.checked, contracts), problems)
            if (problems.isNotEmpty()) return Replay.Refused(problems)
        }
        return settle(staged, removed, repairs)
    }

    /**
     * Puts the records of [reversed] back as they are, then replays [repairs] on them. Relation counterparts are not
     * synchronized: the commit that is taken back wrote both sides, so both sides go back.
     */
    fun replay(
        reversed: Reversal.Reversed,
        repairs: List<EditIntent> = emptyList(),
    ): Replay {
        val staged = StagedRecords(saved)
        staged.records.putAll(reversed.resources)
        reversed.removed.forEach(staged.records::remove)
        return settle(staged, reversed.removed.toMutableSet(), repairs)
    }

    /** Finishes what is [staged] with what the realm owns in it. */
    private fun settle(
        staged: StagedRecords,
        removed: MutableSet<ResourceId>,
        repairs: List<EditIntent>,
    ): Replay {
        val latestResources = saved.resources
        val resources = staged.records
        normalize(resources, latestResources)
        if (repairs.isNotEmpty()) {
            val edit = PreparedEdit(catalog = saved.catalog.generation, expectations = emptyList(), intents = repairs)
            val problems = replayStaged(staged, removed, edit)
            if (problems.isNotEmpty()) return Replay.Refused(problems)
        }
        dropUnreachableTypes(resources, latestResources)
        return Replay.Replayed(resources.filter { (id, value) -> latestResources[id] != value }, removed, deletionReads.toSet())
    }

    /**
     * Applies ordered mutations to one operation's [staged] state. Each intent reads the staged view the intents before
     * it left, whose catalog holds what they declared and whose graph advances with them.
     */
    fun replayStaged(
        staged: StagedRecords,
        removed: MutableSet<ResourceId>,
        edit: PreparedEdit,
    ): List<ValueProblem> {
        val resources = staged.records
        val problems = mutableListOf<ValueProblem>()
        var deletionRunEnd = 0
        val batchIdentity by lazy(LazyThreadSafetyMode.NONE) { canonicalPreparedIntentDigest(edit) }

        edit.intents.forEachIndexed { index, intent ->
            if (problems.isNotEmpty()) return@forEachIndexed
            if (index < deletionRunEnd) return@forEachIndexed
            // Any intent can change what a content type means, so each intent reads the catalog of the view staged so far.
            val catalog = staged.view.catalog.checked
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
                    delete(staged, removed, requested, relations, problems)
                }

                is EditIntent.UnsetFieldWrapper -> {
                    val at = intent.value
                    val before = resourceLinks(resources, at)
                    editField(resources, at, null, catalog, problems)
                    relations.synchronizeValueMutation(before, resources, at, ItemSeed(batchIdentity, index), problems)
                }

                is EditIntent.SetValueWrapper -> {
                    val before = resourceLinks(resources, intent.value.at)
                    editField(resources, intent.value.at, intent.value.value, catalog, problems)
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
                    remove(resources, intent, catalog, problems)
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
        staged: StagedRecords,
        removed: MutableSet<ResourceId>,
        requested: Set<ResourceId>,
        relations: RelationValueSynchronizer,
        problems: MutableList<ValueProblem>,
    ) {
        val resources = staged.records
        val missing = requested.filter { it !in resources && it !in removed }
        if (missing.isNotEmpty()) {
            problems += missing.map { problem(it, "resource_missing") }
            return
        }
        val byRelation = contracts.associateBy(RelationContract::id)
        // Only links that project take part, as the graph judges them on the staged state: a broken link neither
        // cascades nor needs clearing, and it is no reason to refuse.
        val (deleting, reached) =
            staged.view.let { view ->
                view.answers.reading(view, work) { reads ->
                    val endpoints =
                        view.catalog.relations
                            .flatMap { listOf(it.first.id, it.second.id) }
                            .distinct()
                    val deleting = linkedSetOf<ResourceId>()
                    val reached = linkedSetOf<LinkProjection>()
                    val pending = ArrayDeque<ResourceId>().also { it.addAll(requested.filter(resources::containsKey)) }
                    while (pending.isNotEmpty()) {
                        val current = pending.removeFirst()
                        if (!deleting.add(current)) continue
                        with(reads) { judgementsAt(current, endpoints) }.projections(current).forEach { link ->
                            reached += link
                            val contract = byRelation.getValue(link.contract)
                            val endpoint = if (link.first == current) contract.first else contract.second
                            if (endpoint.onDelete == RelationDeletePolicy.CASCADE) {
                                pending += if (link.first == current) link.second else link.first
                            }
                        }
                    }
                    deleting to reached
                }
            }
        deleting.forEach(::recordDeletionReads)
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
        val current = resources[intent.value.at.resource]?.effectiveValue(intent.value.at, catalog)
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
        editField(resources, intent.value.at, current.withItems(next), catalog, problems)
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
        // A record with a misfiled declaration keeps it, used or not, so the save judgement refuses it.
        resources.replaceAll { id, record ->
            if (latest[id] != record && record.misfiledDeclarations(id).isEmpty()) record.withoutUnreachableTypes() else record
        }
    }
}
