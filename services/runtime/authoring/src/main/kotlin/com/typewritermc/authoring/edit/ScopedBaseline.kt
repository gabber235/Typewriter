package com.typewritermc.authoring.edit

import com.typewritermc.authoring.EditBaseline
import com.typewritermc.authoring.EditReads
import com.typewritermc.authoring.ReadContext
import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.DefaultCheckedCatalog
import com.typewritermc.types.catalog.DerivedFailure
import com.typewritermc.types.catalog.DerivedOrigin
import com.typewritermc.types.catalog.DerivedTarget
import com.typewritermc.types.catalog.contentTypesOf
import com.typewritermc.types.ownsResources
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.RelationProjectionDelta
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.authoring_facts.TraversalDirection
import skirout.editor.v1.catalog.EditorCatalog
import skirout.editor.v1.catalog.PublishedType
import skirout.editor.v1.catalog.RelationContract
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.EndpointId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.type_catalog.ValuePath
import skirout.kernel.v1.resource_id.ResourceId

/** A client's catalog of one generation of the realm: the realm's code types, bound to the classes the client has. */
class ClientCatalog(
    published: EditorCatalog,
    bindings: NativeBindingRegistry,
) {
    val generation: CatalogGeneration = published.generation
    val relations: List<RelationContract> = published.relations
    val code: CheckedCatalog = DefaultCheckedCatalog(generation, published.types.map(PublishedType::definition))
    private val codeBindings = bindings.over(code)

    /** This catalog plus what [resources] declare, telling [observe] each declaration it reads. */
    internal fun over(
        resources: Map<ResourceId, AuthoringRecord>,
        observe: (InputIdentity) -> Unit = {},
    ): PlanningCatalog =
        object : PlanningCatalog {
            override val generation = this@ClientCatalog.generation
            override val checked = code.withContent(contentTypesOf(resources::get, NO_COMPUTED_TYPES, observe))
            override val nativeBindings by lazy { codeBindings.over(checked) }
            override val relations = this@ClientCatalog.relations
        }
}

/** Only the realm runs the binds that compute a type. */
private val NO_COMPUTED_TYPES = DerivedOrigin { _, _ -> DerivedTarget.Missing(DerivedFailure.NoBlock) }

/**
 * The part of the saved state one scoped read returned. It plans an edit with the realm's own planner, and knows nothing
 * of the resources outside its scope: reading one of those fails here, and a write that reaches one is refused by the
 * realm for the guard it lacks.
 */
class ScopedBaseline private constructor(
    private val base: ClientCatalog,
    /** What the realm answered. */
    private val read: AuthoringState,
    override val readContext: ReadContext,
    override val resources: Map<ResourceId, AuthoringRecord>,
    /** The saved scope this state was staged from, or null when this is it. */
    private val saved: ScopedBaseline?,
) : AuthoringBaseline<ScopedBaseline>,
    EditBaseline {
    constructor(catalog: ClientCatalog, state: AuthoringState) : this(
        base = catalog,
        read = state,
        readContext = ReadContext(state.generation),
        resources = state.resources.associate { it.id to it.content },
        saved = null,
    )

    override val absent: Set<ResourceId> = read.absent.toSet()

    val window: AdmissionWindow get() = read.window

    override val catalog: PlanningCatalog by lazy { base.over(resources) }

    private val occurrences: Map<LinkOccurrenceId, LinkOccurrence> by lazy {
        ResourceValueMapper.discover(resources).associateBy(LinkOccurrence::id)
    }

    private val links: Set<LinkProjection> by lazy { if (saved == null) read.links.toSet() else stagedLinks(saved) }

    override val facts: AuthoringFacts =
        CapturedAuthoringFacts(resources, base.code) { resource, contract, direction ->
            links.filterTo(linkedSetOf()) { it.contract == contract && it.isAt(resource, direction) }
        }

    /** The scope of this state, whether or not a resource of it exists. */
    internal fun covers(resource: ResourceId): Boolean = resource in resources || resource in absent || saved?.covers(resource) == true

    override fun reads(): EditReads = ScopedReads(this)

    /** The catalog of [view], telling [observe] each declaration it reads. */
    internal fun catalogOf(
        view: ScopedBaseline,
        observe: (InputIdentity) -> Unit,
    ): PlanningCatalog = base.over(view.resources, observe)

    override fun next(
        upserts: Map<ResourceId, AuthoringRecord>,
        removed: Set<ResourceId>,
    ): ScopedBaseline =
        if (upserts.isEmpty() && removed.isEmpty()) {
            this
        } else {
            ScopedBaseline(base, read, readContext, resources + upserts - removed, saved ?: this)
        }

    override fun <T> links(
        work: GraphWork,
        block: (LinkReader) -> T,
    ): T =
        block(
            LinkReader { resource, endpoints ->
                val wanted = endpoints.toSet()
                links.filter { it.isAt(resource, TraversalDirection.BOTH) && it.endpointAt(resource) in wanted }
            },
        )

    override fun <T> preparing(block: (GraphWork) -> T): T = GraphWork.counted({}, block = block)

    /** What [edit] would save, as far as this scope can judge it. */
    internal fun preview(edit: PreparedEdit): Preview =
        when (val replay = preparing { work -> AuthoringMutationPlanner(this, work).replay(edit) }) {
            is Replay.Refused -> {
                Preview.Refused(replay.problems)
            }

            is Replay.Replayed -> {
                val after = next(replay.resources, replay.removed).links
                val relations = RelationProjectionDelta(removals = (links - after).toList(), created = (after - links).toList())
                Preview.Accepted(AuthoringMutationPlan(replay.resources, replay.removed, relations, replay.deletionReads))
            }
        }

    /** The links of [before] this state still holds, with those it gained. */
    private fun stagedLinks(before: ScopedBaseline): Set<LinkProjection> {
        val gone = before.occurrences.values.filter { occurrences[it.id] != it }
        val left = gone.mapTo(hashSetOf()) { it.id.location }
        val removed = before.resources.keys - resources.keys
        val kept =
            before.links.filter { link ->
                link.first !in removed && link.second !in removed && link.ends().none { it in left }
            }
        return kept.toSet() + occurrences.values.filter { before.occurrences[it.id] != it }.mapNotNull(::projected)
    }

    /**
     * What [occurrence] projects to. The realm alone can judge a link to a resource outside the scope, so that one counts
     * as valid here, which only adds the guard the realm asks for when it is.
     */
    private fun projected(occurrence: LinkOccurrence): LinkProjection? {
        if (covers(occurrence.target.resource)) {
            return ResourceValueMapper
                .judgeLink(
                    occurrence,
                    oppositeAt = { at, endpoint -> occurrences[LinkOccurrenceId(endpoint = endpoint, location = at)] },
                    resources = resources,
                    contracts = catalog.relations,
                    catalog = catalog.checked,
                ).projection
        }
        val endpoint = occurrence.id.endpoint
        val contract = catalog.relations.singleOrNull { it.first.id == endpoint || it.second.id == endpoint } ?: return null
        val holder = occurrence.source to occurrence.id.location.path
        val target = occurrence.target.resource to occurrence.target.opposite
        val (first, second) = if (contract.first.id == endpoint) holder to target else target to holder
        return LinkProjection(
            contract = contract.id,
            first = first.first,
            second = second.first,
            firstLocation = first.second,
            secondLocation = second.second,
            inlet = occurrence.target.inlet,
        )
    }

    private fun LinkProjection.endpointAt(resource: ResourceId): EndpointId {
        val contract = catalog.relations.single { it.id == contract }
        return if (first == resource) contract.first.id else contract.second.id
    }
}

private fun LinkProjection.isAt(
    resource: ResourceId,
    direction: TraversalDirection,
): Boolean =
    when (direction) {
        TraversalDirection.FORWARD -> first == resource
        TraversalDirection.REVERSE -> second == resource
        else -> first == resource || second == resource
    }

private fun LinkProjection.ends(): List<ValueLocation> {
    fun at(
        resource: ResourceId,
        path: ValuePath?,
    ) = path?.let { ValueLocation(resource = resource, path = it) }
    return listOfNotNull(at(first, firstLocation), at(second, secondLocation))
}

/** The reads of one gesture on [baseline], and of the edit it ends in, which also sees what it staged so far. */
class ScopedReads private constructor(
    override val baseline: ScopedBaseline,
    readContext: ReadContext,
    /** What the gesture read before this edit of it, or null when this is the gesture. */
    private val gesture: ScopedReads?,
    private val observer: ScopeObserver,
    reading: () -> ScopedBaseline,
) : AuthoredViewReads<ScopedBaseline>(baseline, observer, readContext = readContext, reading = reading),
    EditReads {
    constructor(baseline: ScopedBaseline) :
        this(baseline, ReadContext(baseline.readContext.catalog), gesture = null, ScopeObserver { baseline }, reading = { baseline })

    /** Reads what an edit staged, adding to what [gesture] read, so the edit relies on both. */
    internal constructor(gesture: ScopedReads, staged: () -> ScopedBaseline) :
        this(gesture.baseline, gesture.readContext, gesture, ScopeObserver(gesture.observer.kept, staged), staged)

    override fun health(): ViewReadHealth {
        val own = super.health()
        val before = gesture?.health() ?: return own
        return ViewReadHealth(before.missing + own.missing, before.failures + own.failures, before.incomplete + own.incomplete)
    }

    private var built: Pair<ScopedBaseline, PlanningCatalog>? = null

    private val viewCatalog: PlanningCatalog
        get() {
            val view = view
            built?.takeIf { it.first === view }?.let { return it.second }
            return original.catalogOf(view, ::observeInput).also { built = view to it }
        }

    override val typeCatalog: CheckedCatalog get() = viewCatalog.checked

    override val nativeBindings: NativeBindingRegistry get() = viewCatalog.nativeBindings

    /** The one owner of [resource]: none and more than one both read as no owner, as they do in the realm. */
    override fun owner(resource: ResourceId): ResourceId? =
        original.catalog.relations
            .filter { it.ownsResources }
            .flatMap { relation ->
                observeInput(InputIdentity.Incoming(resource, relation.id, TraversalDirection.REVERSE))
                view.facts.links(resource, relation.id, TraversalDirection.REVERSE)
            }.map(LinkProjection::first)
            .distinct()
            .singleOrNull()
}

/** Refuses a read outside the scope: its answer would be a guess, and the edit would guard that guess as a fact. */
private class ScopeObserver(
    val kept: KeptReads = KeptReads(),
    private val view: () -> ScopedBaseline,
) : ReadObserver {
    override val inputs: Set<InputIdentity> get() = kept.inputs

    override fun observe(identity: InputIdentity) {
        require(identity !is InputIdentity.Selection) { "Only the realm can search every resource. Read the ones this edit needs." }
        identity.readResource()?.let { resource ->
            require(view().covers(resource)) { "The baseline of this edit does not hold resource ${resource.value}. Read it too." }
        }
        kept.observe(identity)
    }
}

private fun InputIdentity.readResource(): ResourceId? =
    when (this) {
        is InputIdentity.Value -> at.resource
        is InputIdentity.Membership -> at.resource
        is InputIdentity.Order -> at.resource
        is InputIdentity.Form -> at.resource
        is InputIdentity.Existence -> resource
        is InputIdentity.Resource -> resource
        is InputIdentity.Incoming -> resource
        is InputIdentity.Types -> resource
        is InputIdentity.Selection, is InputIdentity.Catalog -> null
    }

/** The edit a gesture ends in, on the part of the saved state it read. It relies on everything the gesture read. */
class ScopedEditContext private constructor(
    gesture: ScopedReads,
    invocationId: String,
    session: AuthoringPlanningSession<ScopedBaseline>,
) : WorkingEditContext<ScopedBaseline, ScopedReads>(
        gesture.baseline,
        invocationId,
        session,
        ScopedReads(gesture) { session.view },
    ) {
    constructor(gesture: ScopedReads, invocationId: String) :
        this(gesture, invocationId, AuthoringPlanningSession(gesture.baseline, invocationId, gesture.baseline::preview))
}
