package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.edit.LinkJudgement
import com.typewritermc.formula.chain.AvailableOutputs
import com.typewritermc.formula.chain.ChainLink
import com.typewritermc.formula.chain.ChainOutputs
import com.typewritermc.formula.chain.ChainStop
import com.typewritermc.formula.chain.DeclaredChains
import com.typewritermc.formula.chain.chainLink
import com.typewritermc.formula.chain.chained
import com.typewritermc.formula.chain.readable
import com.typewritermc.formula.chain.sequencesOf
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.graph.Fold
import com.typewritermc.formula.graph.Table
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.realm.authoring.EvidenceEntry
import com.typewritermc.realm.authoring.LinkJudgements
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.chainEvidence
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.toSkir
import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.persistentHashMapOf
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.type_catalog.RelationId
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What a chain can carry on arrival at [resource]: what its conditions and action inputs can read of the entries before
 * it. Null when no chain gets there. It holds only what one resource sees, so an edit elsewhere in the sequence that
 * changes nothing here reaches no formula of it.
 */
internal data class ChainOutputsAt(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<AvailableOutputs?> {
    context(reads: RealmReads)
    override fun compute(): AvailableOutputs? {
        val sequence = reads.read(SequenceOf(resource))
        val entry = resource.chained
        if (sequence != null) return reads.read(SequenceOutputs(sequence)).at(entry)
        return declaredChains().analyse(listOf(entry), emptyList()) { stopAt(it) }.at(entry)
    }
}

/**
 * What the formulas of [resource] can read of the entries a chain passed before it, those of its own [changes] or any other.
 * The firewall between a sequence and a formula, and one entry of a check's evidence in place of every link behind it.
 */
internal data class ReadableOutputs(
    val resource: ResourceId,
    val changes: Boolean,
) : RealmQuery<List<FormulaOutput>>,
    EvidenceEntry {
    context(reads: RealmReads)
    override fun compute(): List<FormulaOutput> {
        val at = resource.chained
        val given = if (changes) stopAt(at)?.type?.let { declaredChains().given(it, linkedFields(at)) } else null
        return reads.read(ChainOutputsAt(resource))?.readable(at, given).orEmpty()
    }

    /** The fields [at] has links in, null for one only its target stores. */
    context(reads: RealmReads)
    private fun linkedFields(at: ResourceIdentity<*>): Set<String?> {
        val sequence = reads.read(SequenceOf(resource)) ?: return emptySet()
        return reads.read(SequenceLinks(sequence)).filter { it.source == at }.mapTo(hashSetOf()) { it.field }
    }

    context(reads: RealmReads)
    override fun entry(): CheckEvidence = chainEvidence(resource, changes, reads.read(this))
}

/** The name of every output [entry] declares, wherever chains take it. Only its type decides that. */
internal data class OutputNamesOf(
    val entry: ResourceId,
) : RealmQuery<Set<String>> {
    context(reads: RealmReads)
    override fun compute(): Set<String> = stopAt(entry.chained)?.let { declaredChains().names(it.definition) }.orEmpty()
}

/** What chains carry through the sequence named [sequence], worked out once for all its entries. */
private data class SequenceOutputs(
    val sequence: ResourceId,
) : RealmQuery<ChainOutputs> {
    context(reads: RealmReads)
    override fun compute(): ChainOutputs = declaredChains().analyse(emptyList(), reads.read(SequenceLinks(sequence))) { stopAt(it) }
}

/** The links of the sequence named [sequence]. */
private data class SequenceLinks(
    val sequence: ResourceId,
) : RealmQuery<Set<ChainLink>> {
    context(reads: RealmReads)
    override fun compute(): Set<ChainLink> = reads.read(Sequences)[sequence.chained].orEmpty()
}

/** The name of the sequence [resource] is in, the least id among what its links connect, or null when it has no links. */
private data class SequenceOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<ResourceId?> {
    context(reads: RealmReads)
    override fun compute(): ResourceId? =
        reads
            .read(Sequences)[resource.chained]
            ?.flatMap { listOf(it.source, it.target) }
            ?.minOf { it.resource.value }
            ?.let { ResourceId(value = it) }
}

/** Every sequence of the draft: the links that connect entries, under each entry they connect. */
private data object Sequences : RealmQuery<Map<ResourceIdentity<*>, Set<ChainLink>>> {
    context(reads: RealmReads)
    override fun compute(): Map<ResourceIdentity<*>, Set<ChainLink>> =
        sequencesOf(
            reads
                .read(ChainLinks(extensions.chains.relations))
                .total.values
                .toSet(),
        )
}

/** Each sound link of [relations], by occurrence: a changed link folds in itself only, and any other link folds in nothing. */
private data class ChainLinks(
    val relations: Set<RelationId>,
) : Fold<RealmEnvironment, LinkOccurrenceId, LinkJudgement, PersistentMap<LinkOccurrenceId, ChainLink>> {
    override val table: Table<RealmEnvironment, LinkOccurrenceId, LinkJudgement> = LinkJudgements
    override val empty: PersistentMap<LinkOccurrenceId, ChainLink> get() = persistentHashMapOf()

    override fun add(
        total: PersistentMap<LinkOccurrenceId, ChainLink>,
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ) = row.projection?.chainLink(relations)?.let { total.put(key, it) } ?: total

    override fun remove(
        total: PersistentMap<LinkOccurrenceId, ChainLink>,
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ) = total.remove(key)
}

context(reads: RealmReads)
private fun declaredChains() = DeclaredChains(extensions.chains, tracked().viewCatalog.checked)

/** What [at] is in the draft, or null when it is gone. Its type is unknown until a creator chose every argument. */
context(reads: RealmReads)
private fun stopAt(at: ResourceIdentity<*>): ChainStop? {
    val binding = tracked().resourceBinding(at.resource.toSkir()) as? Availability.Available ?: return null
    val type = binding.value.type
    return ChainStop(type.definition, (type as? ResourceType.Complete)?.checked)
}
