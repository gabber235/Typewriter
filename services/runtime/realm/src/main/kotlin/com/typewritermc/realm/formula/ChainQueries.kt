package com.typewritermc.realm.formula

import com.typewritermc.authoring.Availability
import com.typewritermc.authoring.edit.LinkJudgement
import com.typewritermc.authoring.field
import com.typewritermc.authoring.of
import com.typewritermc.authoring.root
import com.typewritermc.formula.chain.AvailableOutputs
import com.typewritermc.formula.chain.ChainLink
import com.typewritermc.formula.chain.ChainOutputs
import com.typewritermc.formula.chain.ChainStop
import com.typewritermc.formula.chain.DeclaredChains
import com.typewritermc.formula.chain.DeclaredOutput
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.chain.JoinedInputs
import com.typewritermc.formula.chain.LeftByChanges
import com.typewritermc.formula.chain.USE_VALUES
import com.typewritermc.formula.chain.ValueOrigin
import com.typewritermc.formula.chain.askedInputs
import com.typewritermc.formula.chain.chainLink
import com.typewritermc.formula.chain.chained
import com.typewritermc.formula.chain.pointOf
import com.typewritermc.formula.chain.readable
import com.typewritermc.formula.chain.sequencesOf
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.check.OutputName
import com.typewritermc.formula.check.uncertainValues
import com.typewritermc.formula.graph.Fold
import com.typewritermc.formula.graph.Table
import com.typewritermc.formula.values.CheckFormula
import com.typewritermc.formula.values.FormulasOf
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.library.BookUseDefinition
import com.typewritermc.library.InletDefinition
import com.typewritermc.library.InletTargets
import com.typewritermc.library.OutletDefinition
import com.typewritermc.realm.authoring.CapturedAuthoringReads
import com.typewritermc.realm.authoring.EvidenceEntry
import com.typewritermc.realm.authoring.LinkJudgements
import com.typewritermc.realm.authoring.RealmEnvironment
import com.typewritermc.realm.authoring.RealmQuery
import com.typewritermc.realm.authoring.RealmReads
import com.typewritermc.realm.authoring.behindInlet
import com.typewritermc.realm.authoring.chainEvidence
import com.typewritermc.realm.authoring.extensions
import com.typewritermc.realm.authoring.missedEvidence
import com.typewritermc.realm.authoring.relations
import com.typewritermc.realm.authoring.tracked
import com.typewritermc.types.catalog.ResourceType
import com.typewritermc.types.definition
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.persistentHashMapOf
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.MissedOutput
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.FieldValue
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId
import com.typewritermc.types.ResourceId as AuthorResourceId

/**
 * What a chain can carry on arrival at [resource]: what its conditions and action inputs can read of the entries before
 * it. Null when no chain gets there and it asks for nothing. It holds only what one resource sees, so an edit elsewhere in the sequence that
 * changes nothing here reaches no formula of it.
 */
internal data class ChainOutputsAt(
    override val resource: ResourceId,
    /** For what [resource], a use of a book, hangs behind this outlet. */
    val outlet: AuthorResourceId? = null,
) : ResourceKey(),
    RealmQuery<AvailableOutputs?> {
    context(reads: RealmReads)
    override fun compute(): AvailableOutputs? {
        val entry = outlet?.let { resource.pointOf(it) } ?: resource.chained
        val sequence = reads.read(SequenceOf(entry))
        if (sequence != null) return reads.read(SequenceOutputs(sequence)).at(entry)
        return declaredChains().analyse(listOf(entry), emptyList()) { stopAt(it) }.at(entry)
    }
}

/**
 * How [reader] can have [output] for certain when only some ways bring it, where an entry [asking] for it already stays as
 * it is. Null when no link brings anything to it.
 */
context(reads: RealmReads)
internal fun joinedInputs(
    reader: ResourceId,
    output: OutputName,
    asking: (ResourceId) -> Boolean,
): JoinedInputs? {
    val sequence = reads.read(SequenceOf(reader.chained)) ?: return null
    val carried = reads.read(ChainOutputsAt(reader)) ?: return null
    val produced =
        carried.all.keys.singleOrNull { it.producer.resource == output.producer && it.output.key == output.output } ?: return null
    return reads.read(SequenceOutputs(sequence)).joining(produced, reader.chained) { asking(it.resource.toSkir()) }
}

/**
 * What each link of [resource] into a chain does not bring, though an entry further on reads it.
 * The firewall between a sequence and what its links are told, as [ReadableOutputs] is for its formulas.
 */
internal data class MissedAlong(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<List<MissedOutput>>,
    EvidenceEntry {
    context(reads: RealmReads)
    override fun compute(): List<MissedOutput> {
        val points = tracked().linkedOutlets(resource).map { resource.pointOf(it) }
        return (points + resource.chained).flatMap { from ->
            reads.read(SequenceOf(from))?.let { reads.read(SequenceMisses(it))[from] }.orEmpty()
        }
    }

    context(reads: RealmReads)
    override fun entry(): CheckEvidence = missedEvidence(resource, reads.read(this))
}

/** What the links of the sequence named [sequence] do not bring, by the entry each starts from. */
private data class SequenceMisses(
    val sequence: ResourceIdentity<*>,
) : RealmQuery<Map<ResourceIdentity<*>, List<MissedOutput>>> {
    context(reads: RealmReads)
    override fun compute(): Map<ResourceIdentity<*>, List<MissedOutput>> =
        reads
            .read(SequenceLinks(sequence))
            .filter {
                it.target.path.segments
                    .isEmpty()
            }.mapTo(sortedSetOf(compareBy { it.value })) { it.target.resource.toSkir() }
            .flatMap { reader ->
                reads.read(UncertainReadsOf(reader)).flatMap { (output, called) ->
                    joinedInputs(reader, output) { false }?.unfilled().orEmpty().map { it.source to it.missing(output, called, reader) }
                }
            }.groupBy({ it.first }, { it.second })

    /** The [output] that a formula of [reader] reads and this link does not bring, though other ways to [reader] do. */
    private fun ChainLink.missing(
        output: OutputName,
        called: String,
        reader: ResourceId,
    ) = MissedOutput(
        field = field,
        target = target.resource.toSkir(),
        reader = reader,
        producer = output.producer.toSkir(),
        name = output.output,
        called = called,
    )

    private fun JoinedInputs.unfilled(): List<ChainLink> =
        asked.values.flatMap { filled -> filled.filterValues { it == ValueOrigin.Nowhere }.keys }
}

/** The outputs the formulas of [resource] read that only some ways bring, each with what its entry calls it. */
private data class UncertainReadsOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Map<OutputName, String>> {
    context(reads: RealmReads)
    override fun compute(): Map<OutputName, String> =
        reads
            .read(FormulasOf(resource))
            .filterNot { it.computedAtFunction }
            .flatMap { site -> reads.read(CheckFormula(site.at))?.uncertainValues(site.formula.source).orEmpty() }
            .associate { it.value.output to it.output.called }
}

/**
 * What the formulas at [place] of [resource] can read of the entries a chain passes.
 * The firewall between a sequence and a formula, and one entry of a check's evidence in place of every link behind it.
 */
internal data class ReadableOutputs(
    val resource: ResourceId,
    val place: FormulaPlace,
) : RealmQuery<List<FormulaOutput>>,
    EvidenceEntry {
    context(reads: RealmReads)
    override fun compute(): List<FormulaOutput> {
        if (place is FormulaPlace.Behind) {
            val outlet = place.outlet
            return reads.read(ChainOutputsAt(resource, outlet))?.readable(resource.pointOf(outlet), given = null).orEmpty()
        }
        val at = resource.chained
        val arriving = reads.read(ChainOutputsAt(resource)) ?: return emptyList()
        val type = typeAt(at)?.type ?: return arriving.readable(at, given = null)
        return declaredChains().readable(arriving, at, type, place, linkedFields(at), reads.read(LeftByChangesOf(resource)))
    }

    /** The fields [at] has links in, null for one only its target stores. */
    context(reads: RealmReads)
    private fun linkedFields(at: ResourceIdentity<*>): Set<String?> {
        val sequence = reads.read(SequenceOf(at)) ?: return emptySet()
        return reads.read(SequenceLinks(sequence)).filter { it.source == at }.mapTo(hashSetOf()) { it.field }
    }

    context(reads: RealmReads)
    override fun entry(): CheckEvidence = chainEvidence(resource, place, reads.read(this))
}

/** The name of every output and input [entry] declares, wherever chains take it. */
internal data class OutputNamesOf(
    val entry: ResourceId,
) : RealmQuery<Set<String>> {
    context(reads: RealmReads)
    override fun compute(): Set<String> =
        namesGiven(entry) + reads.read(InputsOf(entry)).map { it.name } + reads.read(LeftByChangesOf(entry)).kept
}

/** The name of every output [entry] itself declares, wherever chains take it. */
context(reads: RealmReads)
internal fun namesGiven(entry: ResourceId): Set<String> =
    typeAt(entry.chained)?.let { declaredChains().names(it.definition, it.type) }.orEmpty()

/**
 * What every link into [resource] fills in. It is all that other entries depend on of one, besides its type and links. An
 * inlet asks for what the entry behind it asks for, and an outlet for what it gives each use.
 */
internal data class InputsOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<Set<DeclaredOutput>> {
    context(reads: RealmReads)
    override fun compute(): Set<DeclaredOutput> {
        val type = typeAt(resource.chained) ?: return emptySet()
        if (type.definition == InletDefinition.id) {
            return tracked().behindInlet(resource)?.let { reads.read(InputsOf(it)) }.orEmpty()
        }
        val needed = declaredChains().needed(type.definition)
        return inputListsOf(resource, type.definition).values.flatMapTo(needed) { it.askedInputs() }
    }
}

/**
 * What the changes of [resource] leave for the entries after it: the names of their `let`s, and what they drop. An edit of
 * those changes that leaves this as it is reaches no other entry.
 */
internal data class LeftByChangesOf(
    override val resource: ResourceId,
) : ResourceKey(),
    RealmQuery<LeftByChanges> {
    context(reads: RealmReads)
    override fun compute(): LeftByChanges {
        val type = typeAt(resource.chained) ?: return LeftByChanges.NOTHING
        val chains = declaredChains()
        val field = chains.keepingField(type.definition) ?: return LeftByChanges.NOTHING
        val changes = tracked().authoredValue(ValueLocation.of(resource, ValuePath.root.field(field))) as? Availability.Available
        return chains.left(resource.chained, type.definition, listOfNotNull(changes?.let { FieldValue(name = field, value = it.value) }))
    }
}

/** The lists of [resource], which is of [definition], that hold its inputs, each at where it is. */
context(reads: RealmReads)
internal fun inputListsOf(
    resource: ResourceId,
    definition: TypeDefinitionId,
): Map<ValueLocation, DataValue> =
    declaredChains()
        .inputFields(definition)
        .map { ValueLocation.of(resource, ValuePath.root.field(it)) }
        .mapNotNull { at -> (tracked().authoredValue(at) as? Availability.Available)?.let { at to it.value } }
        .toMap()

/** What chains carry through the sequence named [sequence], worked out once for all its entries. */
private data class SequenceOutputs(
    val sequence: ResourceIdentity<*>,
) : RealmQuery<ChainOutputs> {
    context(reads: RealmReads)
    override fun compute(): ChainOutputs = declaredChains().analyse(emptyList(), reads.read(SequenceLinks(sequence))) { stopAt(it) }
}

/** The links of the sequence named [sequence]. */
private data class SequenceLinks(
    val sequence: ResourceIdentity<*>,
) : RealmQuery<Set<ChainLink>> {
    context(reads: RealmReads)
    override fun compute(): Set<ChainLink> = reads.read(Sequences)[sequence].orEmpty()
}

/** The name of the sequence [at] is in, the least among what its links connect, or null when it has no links. */
private data class SequenceOf(
    val at: ResourceIdentity<*>,
) : RealmQuery<ResourceIdentity<*>?> {
    context(reads: RealmReads)
    override fun compute(): ResourceIdentity<*>? =
        reads
            .read(Sequences)[at]
            ?.flatMap { listOf(it.source, it.target) }
            ?.minWith(compareBy({ it.resource.value }, { it.path.segments.joinToString() }))
}

/** Every sequence of the draft: the links that connect entries, under each entry they connect. */
private data object Sequences : RealmQuery<Map<ResourceIdentity<*>, Set<ChainLink>>> {
    context(reads: RealmReads)
    override fun compute(): Map<ResourceIdentity<*>, Set<ChainLink>> =
        sequencesOf(
            reads
                // A chain that comes in through an inlet goes on at what the inlet leads to.
                .read(ChainLinks(extensions.chains.relations + InletTargets.contract.id))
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
internal fun declaredChains() = DeclaredChains(extensions.chains, tracked().viewCatalog.checked)

/** Whether chains pass a resource of [type]. */
context(reads: RealmReads)
internal fun isChained(type: TypeDefinitionId): Boolean {
    val catalog = tracked().typeCatalog
    return relations
        .filter { it.id in extensions.chains.relations }
        .flatMap { listOfNotNull(it.first.resource.definition, it.second.resource.definition) }
        .any { it == type || catalog.isNominalSubtype(type, it) }
}

/** What [at] is in the draft, or null when it is gone. Its type is unknown until a creator chose every argument. */
context(reads: RealmReads)
private fun stopAt(at: ResourceIdentity<*>): ChainStop? {
    val stop = typeAt(at) ?: return null
    val resource = at.resource.toSkir()
    val inBook = at.path.segments.isEmpty()
    return when (stop.definition) {
        // Its book knows nothing of whoever links to it, so a chain begins behind it with nothing but the inputs there.
        InletDefinition.id -> if (inBook) stop.copy(isBorder = true) else stop.copy(inputs = reads.read(InputsOf(resource)))

        // Whoever uses the book knows nothing of the chain inside it but what the outlet gives.
        OutletDefinition.id -> stop.copy(inputs = reads.read(InputsOf(resource)), isBorder = !inBook)

        else -> stop.copy(inputs = reads.read(InputsOf(resource)), left = reads.read(LeftByChangesOf(resource)))
    }
}

/** The outlets that [resource], when it is a use of a book, connects something to. */
private fun CapturedAuthoringReads.linkedOutlets(resource: ResourceId): List<AuthorResourceId> {
    val type = configuredType(resource) ?: return emptyList()
    if (!typeCatalog.isNominalSubtype(type, BookUseDefinition.id)) return emptyList()
    val given = (authoredValue(ValueLocation.of(resource, ValuePath.root.field(USE_VALUES))) as? Availability.Available)?.value
    return (given?.unwrapNamed() as? DataValue.RecordWrapper)
        ?.value
        ?.fields
        .orEmpty()
        .map { AuthorResourceId(it.name) }
}

/** What [at] is, before any of its fields is read. */
context(reads: RealmReads)
private fun typeAt(at: ResourceIdentity<*>): ChainStop? {
    val binding = tracked().resourceBinding(at.resource.toSkir()) as? Availability.Available ?: return null
    val type = binding.value.type
    return ChainStop(type.definition, (type as? ResourceType.Complete)?.checked)
}
