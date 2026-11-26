package com.typewritermc.realm.authoring

import com.typewritermc.authoring.RelationSelection
import com.typewritermc.authoring.links
import com.typewritermc.authoring.of
import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.graph.GraphKey
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.InputTable
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.Row
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.realm.catalog.ExtensionCatalog
import com.typewritermc.realm.catalog.code
import com.typewritermc.types.catalog.DerivedOrigin
import com.typewritermc.types.ownsResources
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring_facts.EditExpectation
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.checking.CheckEvidence
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.TypeUse
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId

/** What realm queries read: one immutable view, and services that stay the same for the realm's lifetime. */
class RealmEnvironment internal constructor(
    val view: AuthoringView,
    val services: RealmServices,
)

/**
 * Built once with the view store. A check in a pass and a reader in a commit's fork read through the same ones. The
 * realm passes the check runtime's predicate evaluator and the formula scopes' name lookup; without them, a selection
 * predicate cannot be evaluated and a scope entry of a check's evidence cannot be judged.
 */
class RealmServices(
    val predicates: SelectionPredicateEvaluator = MissingSelectionPredicateEvaluator,
    val limits: ViewReadLimits = ViewReadLimits(),
    val names: NameLookup = MissingNameLookup,
)

/** The query that says what [name] means where the formula at [at] looks it up. */
fun interface NameLookup {
    fun at(
        at: ValueLocation,
        name: String,
    ): RealmQuery<List<ResourceId>>
}

private val MissingNameLookup =
    NameLookup { _, _ -> throw IllegalStateException("A realm without the formula scopes cannot judge what a name means.") }

typealias AuthoringGraph = TrackedGraph<RealmEnvironment>
typealias RealmQuery<T> = Query<RealmEnvironment, T>
typealias RealmReads = QueryReads<RealmEnvironment>

// Private to this file: a query reads records, links and ids through Fact, ProjectionAt or tracked(), so its evidence
// is complete. Values are read from AuthoredValues, keyed by location.

/** This resource's slice of the view's stored links. */
private data class LinksInput(
    val resource: ResourceId,
) : InputKey<RealmEnvironment, LinkSlice> {
    override fun read(environment: RealmEnvironment) = environment.view.linkSlice(resource)
}

private data object ResourceIdsInput : InputKey<RealmEnvironment, Set<ResourceId>> {
    override fun read(environment: RealmEnvironment) = environment.view.resources.keys
}

/** One read fact. Its value is the commit guard expectations for that fact, which is how evidence is built. */
data class Fact(
    val identity: InputIdentity,
) : RealmQuery<List<EditExpectation>> {
    @OptIn(UntrackedEnvironment::class)
    context(reads: RealmReads)
    override fun compute(): List<EditExpectation> {
        val view = reads.environment.view
        return when (identity) {
            // Incoming's value comes from the judged projection, so a retyped end reruns it, not only a stored change.
            is InputIdentity.Incoming -> {
                val judged = reads.read(ProjectionAt(identity.resource))
                view.catalog.relations.filter { identity.relation == null || it.id == identity.relation }.map { contract ->
                    EditExpectation.links(
                        identity.resource,
                        contract.id,
                        TraversalDirection.BOTH,
                        judged.projections.filterTo(linkedSetOf()) {
                            it.contract == contract.id && (it.first == identity.resource || it.second == identity.resource)
                        },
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
        is InputIdentity.Value -> reads.follow(AuthoredValues, identity.at.valuePrefix)
        is InputIdentity.Membership -> reads.follow(AuthoredValues, identity.at.valuePrefix)
        is InputIdentity.Order -> reads.follow(AuthoredValues, identity.at.valuePrefix)
        is InputIdentity.Form -> reads.read(AuthoredValues.row(identity.at))
        is InputIdentity.Existence -> reads.read(AuthoredValues.row(ValueLocation.of(identity.resource)))
        is InputIdentity.Types -> reads.read(AuthoredValues.row(ValueLocation.of(identity.resource)))
        is InputIdentity.Resource -> reads.follow(AuthoredValues, ValueLocation.of(identity.resource).valuePrefix)
        is InputIdentity.Incoming, is InputIdentity.Selection, is InputIdentity.Catalog -> error("$identity reads no authored value.")
    }
}

/** Judges one resource's slice of links through the tracked reader, so every record and declaration it read is its evidence. */
internal data class ProjectionAt(
    val resource: ResourceId,
) : RealmQuery<ResourceProjection> {
    context(reads: RealmReads)
    override fun compute(): ResourceProjection = tracked().judge(resource, reads.read(LinksInput(resource)))
}

/** What a graph read needs at one node in one selection. A graph read reads it only at the nodes it visits. */
internal data class LinksAt(
    val resource: ResourceId,
    val selection: RelationSelection,
) : RealmQuery<NodeLinks> {
    context(reads: RealmReads)
    override fun compute(): NodeLinks = tracked().linksAt(resource, reads.read(ProjectionAt(resource)), selection)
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

/** The links [resource] itself stores at [endpoint], unjudged: they change only with those links of its record. */
context(reads: RealmReads)
internal fun ownLinksAt(
    resource: ResourceId,
    endpoint: EndpointId,
): Collection<LinkOccurrence> = reads.read(StoredLinks.rows(listOf(resource, endpoint))).values

// The only opt ins outside Fact. Each builds a tracked reader, or reads what only a new generation changes, and a new
// generation resets the graph.

/** Authored reads recorded on the running query: the one reader a query uses for records, ids and links. */
@OptIn(UntrackedEnvironment::class)
context(reads: RealmReads)
internal fun tracked(): CapturedAuthoringReads =
    CapturedAuthoringReads(
        AuthoredReadView.Original(reads.environment.view),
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

/** Records each read as a fact of the running query, and reads graph links through the graph. */
internal class TrackedRecorder(
    private val reads: RealmReads,
) : ObservationRecorder {
    override fun observe(identity: InputIdentity) {
        reads.read(Fact(identity))
    }

    override fun graphLinks(reads: CapturedAuthoringReads): GraphLinks =
        GraphLinks { resource, selection -> this.reads.read(LinksAt(resource, selection)) }

    override fun derivedTypes(reads: CapturedAuthoringReads): DerivedOrigin =
        DerivedOrigin { owner, key -> this.reads.read(DerivedTypeOf(owner, key)) }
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
        (linkSlices.keys + before.linkSlices.keys)
            .filter { linkSlices[it] !== before.linkSlices[it] }
            .forEach { resource ->
                add(LinksInput(resource))
                val earlier = before.linkSlice(resource).ownById
                val later = linkSlice(resource).ownById
                (earlier.keys + later.keys).filter { earlier[it] != later[it] }.forEach { add(Row(StoredLinks, it)) }
            }
    }
