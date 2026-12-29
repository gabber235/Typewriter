package com.typewritermc.realm.authoring

import com.typewritermc.authoring.RelationSelection
import com.typewritermc.authoring.edit.LinkJudgement
import com.typewritermc.authoring.edit.MissingSelectionPredicateEvaluator
import com.typewritermc.authoring.edit.SelectionPredicateEvaluator
import com.typewritermc.authoring.edit.ViewReadLimits
import com.typewritermc.authoring.edit.expectations
import com.typewritermc.authoring.edit.fitInOrder
import com.typewritermc.authoring.edit.projectionKey
import com.typewritermc.authoring.edit.sortedByKeyOnce
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.graph.EachTable
import com.typewritermc.formula.graph.Fold
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.IndexTable
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.InputTable
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.Row
import com.typewritermc.formula.graph.Table
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ResourceKey
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.valueChanges
import com.typewritermc.formula.values.valuePrefix
import com.typewritermc.imprint.EntryTypeId
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.catalog.ExtensionCatalog
import com.typewritermc.realm.catalog.code
import com.typewritermc.types.canonicalText
import com.typewritermc.types.ownsResources
import kotlinx.collections.immutable.PersistentMap
import kotlinx.collections.immutable.persistentHashMapOf
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.checking.MissedOutput
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/**
 * What realm queries read: one immutable view, and services that stay the same for the realm's lifetime. As a
 * [ValueSource] it gives the shared value queries the view's records, read through [RealmServices.values], so each read
 * is a fact of the view and a check's evidence stays complete.
 */
class RealmEnvironment internal constructor(
    val view: AuthoringView,
    val services: RealmServices,
) : ValueSource {
    override val records: Map<ResourceId, AuthoringRecord> get() = view.resources

    // A value query runs on the graph whose environment this is, so its reads are a realm query's reads.
    @Suppress("UNCHECKED_CAST")
    override fun values(reads: QueryReads<ValueSource>): ValueReads = services.values.of(reads as RealmReads)
}

/**
 * Built once with the view store. A check in a pass and a reader in a commit's fork read through the same ones. The
 * realm passes the check runtime's predicate evaluator and the formula scopes' name lookup; without them, a selection
 * predicate cannot be evaluated and a scope entry of a check's evidence cannot be judged. [values] has no default: the
 * formula layer gives it, and a realm without it could not read a single value.
 */
class RealmServices(
    val predicates: SelectionPredicateEvaluator = MissingSelectionPredicateEvaluator,
    val limits: ViewReadLimits = ViewReadLimits(),
    val names: NameLookup = MissingNameLookup,
    val values: RealmValues,
)

/**
 * The query that says what [name] means where the formula at [at] looks it up, behind the name of a [book] when there is one.
 * It answers null when no imported book goes by [book].
 */
fun interface NameLookup {
    fun at(
        at: ValueLocation,
        name: String,
        book: String?,
    ): RealmQuery<List<ResourceId>?>
}

/**
 * How the shared value queries read the realm, built per query run on [RealmReads]: records and values as facts of the
 * view, names through the formula scopes, exports through the hooks. The formula layer gives it, as it gives [NameLookup].
 */
interface RealmValues {
    fun of(reads: RealmReads): ValueReads

    /** The query that says what each link of [entry] does not bring, though an entry further on reads it. */
    fun missedAlong(entry: ResourceId): RealmQuery<List<MissedOutput>>
}

private val MissingNameLookup =
    NameLookup { _, _, _ -> throw IllegalStateException("A realm without the formula scopes cannot judge what a name means.") }

typealias AuthoringGraph = TrackedGraph<RealmEnvironment>
typealias RealmQuery<T> = Query<RealmEnvironment, T>
typealias RealmReads = QueryReads<RealmEnvironment>

// Private to this file: a query reads records, links and ids through Fact, the link judgements or tracked(), so its
// evidence is complete. Values are read from RecordValues, keyed by location.

private data object ResourceIdsInput : InputKey<RealmEnvironment, Set<ResourceId>> {
    override fun read(environment: RealmEnvironment) = environment.view.resources.keys
}

/** One read fact. Its value is the commit guard expectations for that fact, which is how evidence is built. */
data class Fact(
    val identity: InputIdentity,
) : RealmQuery<List<EditExpectation>> {
    /** Mixes in the kind of fact, since the facts of one resource or location differ only in kind. */
    override fun hashCode(): Int = 31 * identity.javaClass.name.hashCode() + identity.hashCode()

    @OptIn(UntrackedEnvironment::class)
    context(reads: RealmReads)
    override fun compute(): List<EditExpectation> {
        val view = reads.environment.view
        return when (identity) {
            // Incoming's value comes from the link judgements, so a retyped end reruns it, not only a stored change.
            is InputIdentity.Incoming -> {
                view.catalog.relations.filter { identity.relation == null || it.id == identity.relation }.map { contract ->
                    EditExpectation.links(
                        identity.resource,
                        contract.id,
                        identity.direction,
                        judgedAtEnd(identity.resource, contract, identity.direction),
                    )
                }
            }

            is InputIdentity.Selection -> {
                reads.read(ResourceIdsInput)
                view.expectations(identity)
            }

            is InputIdentity.Catalog -> {
                // Only a new generation changes it, and a new generation resets the graph.
                emptyList()
            }

            else -> {
                follow(identity)
                view.expectations(identity)
            }
        }
    }
}

/**
 * Records what [identity] depends on among the authored values: a value, its members or their order follow every row
 * under its location; a form, an existence or the declared types read the one row whose shape holds them; a whole
 * resource follows every row under its root.
 */
context(reads: RealmReads)
private fun follow(identity: InputIdentity) {
    when (identity) {
        is InputIdentity.Value -> reads.follow(RecordValues, identity.at.valuePrefix)
        is InputIdentity.Membership -> reads.follow(RecordValues, identity.at.valuePrefix)
        is InputIdentity.Order -> reads.follow(RecordValues, identity.at.valuePrefix)
        is InputIdentity.Form -> reads.read(RecordValues.row(identity.at))
        is InputIdentity.Existence -> reads.read(RecordValues.row(ValueLocation.of(identity.resource)))
        is InputIdentity.Types -> reads.read(RecordValues.row(ValueLocation.of(identity.resource)))
        is InputIdentity.Resource -> reads.follow(RecordValues, ValueLocation.of(identity.resource).valuePrefix)
        is InputIdentity.Incoming, is InputIdentity.Selection, is InputIdentity.Catalog -> error("$identity reads no authored value.")
    }
}

/**
 * What a graph read needs at one node in one selection. A graph read reads it only at the nodes it visits, and it reads
 * only the judgements of the links at the selected endpoints, so a link added at another endpoint never reruns it.
 */
internal data class LinksAt(
    val resource: ResourceId,
    val selection: RelationSelection,
) : RealmQuery<NodeLinks> {
    context(reads: RealmReads)
    override fun compute(): NodeLinks {
        val authored = tracked()
        val endpoints =
            selectedContracts(
                authored.viewCatalog.relations,
                selection,
            ).flatMap { listOf(it.first.id, it.second.id) }.distinct()
        return authored.linksAt(resource, judgementsAt(resource, endpoints).projection(resource), selection)
    }
}

/**
 * The judgement of each stored link on its own, keyed as [StoredLinks] keys it, so a reader of the links one resource
 * holds at one endpoint reads only those judgements. Adding a link judges that link alone: an element added to a page
 * leaves the judgements of every other element in place.
 */
internal data object LinkJudgements : EachTable<RealmEnvironment, LinkOccurrenceId, LinkOccurrence, LinkJudgement> {
    override val source: Table<RealmEnvironment, LinkOccurrenceId, LinkOccurrence> = StoredLinks

    context(reads: RealmReads)
    override fun derive(
        key: LinkOccurrenceId,
        row: LinkOccurrence,
    ): LinkJudgement =
        tracked().judgeLink(
            row,
        ) { location, endpoint -> reads.read(StoredLinks.row(LinkOccurrenceId(endpoint = endpoint, location = location))) }
}

/** Where a link ends: the resource it targets and the endpoint it is stored at. */
internal data class LinkEnd(
    val target: ResourceId,
    val endpoint: EndpointId,
)

/** The judgement of each link, filed under the resource it targets and its endpoint: what points at a node. */
internal data object LinksInto : IndexTable<RealmEnvironment, LinkOccurrenceId, LinkJudgement, LinkEnd, LinkJudgement> {
    override val source: Table<RealmEnvironment, LinkOccurrenceId, LinkJudgement> = LinkJudgements

    override fun path(key: LinkEnd): List<Any> = listOf(key.target, key.endpoint)

    context(reads: RealmReads)
    override fun entries(
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ): Map<LinkEnd, LinkJudgement> = mapOf(LinkEnd(row.occurrence.target.resource, key.endpoint) to row)
}

/**
 * The links [resource] holds that are broken or do not fit its schema, by occurrence: an added link folds in its own
 * judgement only.
 */
internal data class FaultyLinksOf(
    override val resource: ResourceId,
) : ResourceKey(),
    Fold<RealmEnvironment, LinkOccurrenceId, LinkJudgement, Map<LinkOccurrenceId, LinkJudgement>> {
    override val table: Table<RealmEnvironment, LinkOccurrenceId, LinkJudgement> = LinkJudgements
    override val prefix: List<Any> get() = listOf(resource)
    override val empty: Map<LinkOccurrenceId, LinkJudgement> get() = emptyMap()

    override fun add(
        total: Map<LinkOccurrenceId, LinkJudgement>,
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ) = if (row.fit == null && row.problem == null) total else total + (key to row)

    override fun remove(
        total: Map<LinkOccurrenceId, LinkJudgement>,
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ) = total - key
}

/** The judgements at one node: the links it holds and the links that target it. */
internal data class NodeJudgements(
    val own: List<LinkJudgement>,
    val into: List<LinkJudgement>,
) {
    /** Every link projection at [resource], each once, in projection order. */
    fun projections(resource: ResourceId): List<LinkProjection> =
        (own + into)
            .mapNotNullTo(linkedSetOf()) { it.projection?.takeIf { p -> p.first == resource || p.second == resource } }
            .sortedByKeyOnce(::projectionKey)

    /** These judgements as the projection of one resource's slice, which a graph read takes. */
    fun projection(resource: ResourceId): ResourceProjection =
        ResourceProjection(
            projections = projections(resource),
            own = own.map { it.occurrence },
            into = into.map { it.occurrence },
            problems = own.mapNotNull { it.problem }.distinct(),
            fit = own.fitInOrder(),
        )
}

/** The judgements of the links [resource] holds at [endpoints] and of the links into it at those endpoints. */
context(reads: RealmReads)
internal fun judgementsAt(
    resource: ResourceId,
    endpoints: Collection<EndpointId>,
): NodeJudgements =
    NodeJudgements(
        own = endpoints.flatMap { reads.read(LinkJudgements.rows(listOf(resource, it))).values },
        into = endpoints.flatMap { reads.read(LinksInto.row(LinkEnd(resource, it))).orEmpty().values },
    )

/**
 * The judgements of the links of [contract] that can put [resource] at [direction]'s end: as the first end it holds
 * links at the first endpoint and is the target of links at the second, and the reverse as the second end.
 */
context(reads: RealmReads)
private fun judgementsAtEnd(
    resource: ResourceId,
    contract: RelationContract,
    direction: TraversalDirection,
): NodeJudgements {
    val (own, into) =
        when (direction) {
            TraversalDirection.FORWARD -> listOf(contract.first.id) to listOf(contract.second.id)
            TraversalDirection.REVERSE -> listOf(contract.second.id) to listOf(contract.first.id)
            else -> listOf(contract.first.id, contract.second.id).distinct().let { it to it }
        }
    return NodeJudgements(
        own = own.flatMap { reads.read(LinkJudgements.rows(listOf(resource, it))).values },
        into = into.flatMap { reads.read(LinksInto.row(LinkEnd(resource, it))).orEmpty().values },
    )
}

/** The judged links of [contract] with [resource] at [direction]'s end: what a links fact holds. */
context(reads: RealmReads)
private fun judgedAtEnd(
    resource: ResourceId,
    contract: RelationContract,
    direction: TraversalDirection,
): Set<LinkProjection> =
    judgementsAtEnd(resource, contract, direction)
        .projections(resource)
        .filterTo(linkedSetOf()) { it.contract == contract.id && it.hasEnd(resource, direction) }

/** Every judged link with [resource] at either end, of any relation, each once in projection order. */
context(reads: RealmReads)
internal fun judgedLinksAt(resource: ResourceId): List<LinkProjection> =
    judgementsAt(resource, relations.flatMap { listOf(it.first.id, it.second.id) }.distinct()).projections(resource)

/**
 * Every judged link of the view, by occurrence: what a saved state replies with. A changed link folds in its own
 * judgement only, so a reply after a commit judges only the links the commit reached.
 */
internal data object JudgedLinks :
    Fold<RealmEnvironment, LinkOccurrenceId, LinkJudgement, PersistentMap<LinkOccurrenceId, LinkProjection>> {
    override val table: Table<RealmEnvironment, LinkOccurrenceId, LinkJudgement> = LinkJudgements
    override val empty: PersistentMap<LinkOccurrenceId, LinkProjection> get() = persistentHashMapOf()

    override fun add(
        total: PersistentMap<LinkOccurrenceId, LinkProjection>,
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ) = row.projection?.let { total.put(key, it) } ?: total

    override fun remove(
        total: PersistentMap<LinkOccurrenceId, LinkProjection>,
        key: LinkOccurrenceId,
        row: LinkJudgement,
    ) = total.remove(key)
}

/** Whether [resource] is this link's end on [direction]'s side, either side for [TraversalDirection.BOTH]. */
private fun LinkProjection.hasEnd(
    resource: ResourceId,
    direction: TraversalDirection,
): Boolean =
    when (direction) {
        TraversalDirection.FORWARD -> first == resource
        TraversalDirection.REVERSE -> second == resource
        else -> first == resource || second == resource
    }

/**
 * Every link the view's resources store, unjudged, one row per occurrence, keyed under the resource that holds it, then
 * its endpoint, then its location. A reader of the links one resource holds at one endpoint follows only those rows, so
 * a link added elsewhere in that resource, such as an element listed on its page, never reruns it.
 */
private data object StoredLinks : InputTable<RealmEnvironment, LinkOccurrenceId, LinkOccurrence> {
    override fun path(key: LinkOccurrenceId): List<Any> = listOf<Any>(key.location.resource, key.endpoint) + key.location.path.segments

    override fun read(
        environment: RealmEnvironment,
        key: LinkOccurrenceId,
    ): LinkOccurrence? = environment.view.linkSlice(key.location.resource).ownById[key]

    override fun readUnder(
        environment: RealmEnvironment,
        prefix: List<Any>,
    ): Map<LinkOccurrenceId, LinkOccurrence> {
        val view = environment.view
        val holders = if (prefix.isEmpty()) view.linkSlices.keys else listOfNotNull(prefix.first() as? ResourceId)
        return holders
            .flatMap { view.linkSlice(it).own }
            .filter { path(it.id).let { at -> at.size >= prefix.size && at.subList(0, prefix.size) == prefix } }
            .associateByTo(LinkedHashMap()) { it.id }
    }
}

// The only opt ins outside Fact. Each builds a tracked reader, or reads what only a new generation changes, and a new
// generation resets the graph.

/** Authored reads recorded on the running query: the one reader a query uses for records, ids and links. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal fun tracked(): CapturedAuthoringReads =
    CapturedAuthoringReads(
        reads.environment.view,
        TrackedRecorder(reads),
        reads.environment.services.predicates,
        reads.environment.services.limits,
    )

/** The extensions of this view's code catalog. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val extensions: ExtensionCatalog get() = reads.environment.view.catalog.code.extensions

/** The code types formulas name by their source name, each with its extension. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val formulaTypeNames: Map<String, List<CatalogType>> get() = reads.environment.view.catalog.code.formulaTypeNames

/** The extensions formulas qualify code types by. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val formulaExtensions: Set<ExtensionName> get() = reads.environment.view.catalog.code.formulaExtensions

/** The relations of the view's catalog. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val relations: List<RelationContract> get() = reads.environment.view.catalog.relations

/** The view's code catalog, without what its resources declare: only a new generation changes it. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val codeCatalog: AuthoringCatalogLease get() = reads.environment.view.catalog.code

/** The relations of the view's catalog that own resources. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val ownershipRelations: List<RelationContract>
    get() =
        reads.environment.view.catalog.relations
            .filter { it.ownsResources }

/** The generation of the view's catalog. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal val generation get() = reads.environment.view.catalog.generation

/**
 * Why no engine of the realm runs entries of [type], each need phrased to follow "it": nothing when an engine runs them,
 * nothing handles them, or nothing is known yet. A check's evidence holds it as one entry, so a commit reply judges it
 * against the coverage its view holds.
 */
internal data class EngineCoverageOf(
    val type: TypeDefinitionId,
) : InputKey<RealmEnvironment, List<String>>,
    EvidenceEntry {
    override fun read(environment: RealmEnvironment): List<String> =
        environment.view.coverage.unrun[EntryTypeId(type.canonicalText)]
            .orEmpty()

    context(reads: RealmReads)
    override fun entry(): CheckEvidence = CheckEvidence.createCoverage(entryType = type, unrun = reads.read(this))
}

/** The coverage inputs of the entry types whose coverage differs between [before] and this view. */
private fun AuthoringView.coverageChanges(before: AuthoringView): List<EngineCoverageOf> {
    if (coverage == before.coverage) return emptyList()
    val now = coverage.unrun
    val then = before.coverage.unrun
    return (now.keys + then.keys)
        .filter { now[it].orEmpty() != then[it].orEmpty() }
        .map { EngineCoverageOf(TypeDefinitionId.serializer.fromJsonCode(it.canonicalText)) }
}

/** A query a check's evidence holds as one entry of its own, without the facts it read to answer. */
internal interface EvidenceEntry {
    context(reads: RealmReads)
    fun entry(): CheckEvidence
}

/**
 * What this query read at this revision as a check's evidence: the facts it read, also through a memo, with each
 * [EvidenceEntry] it read as one entry in place of what that entry read. Which checks exist is not what a check read,
 * so it does not enter [stopAt]'s queries.
 */
context(reads: RealmReads)
internal fun RealmQuery<*>.evidence(stopAt: (GraphKey<*>) -> Boolean): List<CheckEvidence> =
    reads
        .readsOf(this) { stopAt(it) || it is EvidenceEntry }
        .flatMap { key ->
            when (key) {
                is Fact -> reads.read(key).map(CheckEvidence::FactWrapper)
                is EvidenceEntry -> listOf(key.entry())
                else -> emptyList()
            }
        }.distinct()

/** Records each read as a fact of the running query, and reads each answer as the running query's own read. */
internal class TrackedRecorder(
    private val reads: RealmReads,
) : ObservationRecorder {
    override fun observe(identity: InputIdentity) {
        reads.read(Fact(identity))
    }

    override fun <T> answer(
        reads: CapturedAuthoringReads,
        query: RealmQuery<T>,
    ): T = this.reads.read(query)
}

/** A lease on one view and reads pinned to it, taken together. The view's catalog stays open with the lease. */
class PinnedReads internal constructor(
    private val lease: AuthoringLease,
    val reads: RealmReads,
) : AutoCloseable {
    val view: AuthoringView get() = lease.root

    override fun close() = lease.close()
}

/**
 * The inputs whose value may differ between [before] and this view of the same generation: the value rows a changed
 * record changed and the stored link rows a changed slice changed, found by reference comparisons, so install runs it under the view lock: an untouched record, value
 * and slice keep their identity.
 */
internal fun AuthoringView.changesFrom(before: AuthoringView): Set<InputKey<RealmEnvironment, *>> =
    buildSet {
        (resources.keys + before.resources.keys)
            .filter { resources[it] !== before.resources[it] }
            .forEach { addAll(valueChanges(it, before.resources[it], resources[it])) }
        if (resources.keys != before.resources.keys) add(ResourceIdsInput)
        addAll(coverageChanges(before))
        addAll(serverChanges(before))
        (linkSlices.keys + before.linkSlices.keys)
            .filter { linkSlices[it] !== before.linkSlices[it] }
            .forEach { resource ->
                val earlier = before.linkSlice(resource).ownById
                val later = linkSlice(resource).ownById
                (earlier.keys + later.keys).filter { earlier[it] != later[it] }.forEach { add(Row(StoredLinks, it)) }
            }
    }

/**
 * [changesFrom] where only the records of [touched] may differ, as between staged views: a staged write changes the
 * values and stored links of the records it writes, so the cost follows the writes and not the realm.
 */
internal fun AuthoringView.changesAmong(
    before: AuthoringView,
    touched: Set<ResourceId>,
): Set<InputKey<RealmEnvironment, *>> =
    buildSet {
        touched
            .filter { resources[it] !== before.resources[it] }
            .forEach { addAll(valueChanges(it, before.resources[it], resources[it])) }
        if (touched.any { (it in resources) != (it in before.resources) }) add(ResourceIdsInput)
        touched
            .filter { linkSlices[it] !== before.linkSlices[it] }
            .forEach { resource ->
                val earlier = before.linkSlice(resource).ownById
                val later = linkSlice(resource).ownById
                (earlier.keys + later.keys).filter { earlier[it] != later[it] }.forEach { add(Row(StoredLinks, it)) }
            }
    }
