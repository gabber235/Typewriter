package com.typewritermc.realm.authoring

import com.typewritermc.authoring.ReadContext
import com.typewritermc.checking.InputIdentity
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.catalog.ViewCatalogLease
import com.typewritermc.realm.catalog.code
import com.typewritermc.realm.catalog.over
import com.typewritermc.services.libs.utils.closeAll
import com.typewritermc.types.catalog.contentTypesOf
import com.typewritermc.types.immutableMapCopy
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.SelectionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.util.IdentityHashMap
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * Captures saved resources and their catalog as the baseline for one authoring observation.
 *
 * Links and graph projections are derived from the captured fields. The view store owns catalog retention;
 * callers needing the view beyond a synchronous read hold an [AuthoringLease]. Operation overlays can share
 * the observation identity while carrying request local values, without installing them as saved state.
 */
@ConsistentCopyVisibility
data class AuthoringView internal constructor(
    val catalog: AuthoringCatalogLease,
    val resources: Map<ResourceId, AuthoringRecord>,
    val links: Map<LinkOccurrenceId, LinkOccurrence>,
    /** Identifies this saved view until replacement, including across state transfer chunks. */
    val observationId: String =
        UUID
            .randomUUID()
            .toString(),
    /** Each resource's stored links. A view prepared from another shares every slice its change did not touch. */
    internal val linkSlices: Map<ResourceId, LinkSlice> = links.values.slices(),
    /** What names mean in this view and which resources sit on a cycle; only a view of the realm's store can say. */
    internal val answers: ViewAnswers = ViewAnswers.NONE,
) {
    internal val readContext = ReadContext(catalog.generation)
    private val judgements =
        JudgedSlices { resource ->
            CapturedAuthoringReads(AuthoredReadView.Original(this)).judge(resource, linkSlice(resource))
        }

    internal fun linkSlice(resource: ResourceId): LinkSlice = linkSlices[resource] ?: LinkSlice.EMPTY

    /** What binds compute over this view. */
    internal val binds by lazy { ViewBinds(AuthoredReadView.Original(this)) }

    /**
     * This view with [resources] in place of its own, sharing the links of every record it kept: what an operation or a
     * plan reads, and what binds compute over, before anything is saved.
     */
    internal fun staged(resources: Map<ResourceId, AuthoringRecord>): AuthoredReadView.Staged =
        AuthoredReadView.Staged(this, resources) {
            resources
                .flatMap { (id, record) ->
                    if (this.resources[id] === record) linkSlice(id).own else ResourceValueMapper.discover(mapOf(id to record))
                }.associateBy(LinkOccurrence::id)
                .immutableMapCopy()
        }

    /** [resource]'s slice judged once for this view with a plain reader over it. */
    internal fun judged(resource: ResourceId): ResourceProjection = judgements[resource]

    /** Every judged slice folded together; the planner, publication and relation reads read it, a check pass never does. */
    internal val projection by lazy { linkSlices.keys.map(::judged).fold() }

    /** This view's facts: what edit expectations compare, which never ask what a name means. */
    internal val facts: AuthoringFacts by lazy { CapturedAuthoringFacts(resources) { id -> judged(id).projections } }

    /** What names mean in this view and which resources sit on a cycle, counting the graph work of each answer on [work]. */
    internal fun answering(work: GraphWork): GraphAnswers = GraphAnswers(this, work)

    /**
     * The graph that reads this view, made on first need and kept for the view's whole life: names judged here, binding
     * over it and capture evaluation share it, so nothing the view computed is ever computed again for it. For a view of
     * the live graph's catalog generation it is a fork of the live graph, which keeps answering the view whatever commits
     * since, and installing this view merges it into the live graph when the live graph is still where the fork was made.
     * For a view of another generation, or once the live graph was reset to another catalog, it is a graph of its own
     * that shares nothing with the live graph and that nothing makes stale.
     */
    internal val fork = AtomicReference<AuthoringGraph?>()
}

/**
 * What the realm's graph answers about a view that its facts cannot: what a name means where a formula looks it up, and
 * whether a resource sits on a cycle of a relation. Each answer counts its work on a [GraphWork].
 */
internal interface ViewAnswers {
    /**
     * Runs [block] on reads pinned to [view], counting on [work]: the live graph's while [view] is current, and otherwise
     * those of [view]'s own graph ([AuthoringViewStore.forkAt]). When a commit overtakes the live reads, [block] runs once
     * more on [view]'s own graph, which no commit makes stale, so a read finishes in at most twice its work however many
     * commits land meanwhile. [block] may therefore run twice and keeps what it learns in its result.
     */
    fun <T> reading(
        view: AuthoringView,
        work: GraphWork,
        block: (RealmReads) -> T,
    ): T

    /** Whether [view] is the store's current view. A view that stopped being current never becomes current again. */
    fun isCurrent(view: AuthoringView): Boolean

    /** Runs [block] on fresh work and records what it counted under [operation]. */
    fun <T> counting(
        operation: GraphOperation,
        block: (GraphWork) -> T,
    ): T

    fun nameAt(
        view: AuthoringView,
        at: ValueLocation,
        name: String,
        work: GraphWork,
    ): List<ResourceId>

    fun onCycle(
        view: AuthoringView,
        resource: ResourceId,
        relation: RelationId,
        work: GraphWork,
    ): Boolean

    companion object {
        val NONE: ViewAnswers =
            object : ViewAnswers {
                override fun <T> reading(
                    view: AuthoringView,
                    work: GraphWork,
                    block: (RealmReads) -> T,
                ): T = throw IllegalStateException("Only a view of the realm's store reads the realm's graph.")

                override fun isCurrent(view: AuthoringView): Boolean = false

                override fun <T> counting(
                    operation: GraphOperation,
                    block: (GraphWork) -> T,
                ): T = throw IllegalStateException("Only a view of the realm's store records graph work.")

                override fun nameAt(
                    view: AuthoringView,
                    at: ValueLocation,
                    name: String,
                    work: GraphWork,
                ): List<ResourceId> = throw IllegalStateException("Only a view of the realm's store can judge what a name means.")

                override fun onCycle(
                    view: AuthoringView,
                    resource: ResourceId,
                    relation: RelationId,
                    work: GraphWork,
                ): Boolean = throw IllegalStateException("Only a view of the realm's store can judge whether a resource sits on a cycle.")
            }
    }
}

/** Judgements of slices, each computed once on first read. */
private class JudgedSlices(
    private val judge: (ResourceId) -> ResourceProjection,
) {
    private val judged = ConcurrentHashMap<ResourceId, ResourceProjection>()

    // Not computeIfAbsent: judging reads the catalog, and a reader may ask this map again on the same thread.
    operator fun get(resource: ResourceId): ResourceProjection =
        judged[resource] ?: judge(resource).let { judged.putIfAbsent(resource, it) ?: it }
}

data class AuthoringViewDelta(
    val upsertedResources: Map<ResourceId, AuthoringRecord> = emptyMap(),
    val removedResources: Set<ResourceId> = emptySet(),
    val catalog: AuthoringCatalogLease? = null,
)

data class AuthoringSeed(
    val resources: Map<ResourceId, AuthoringRecord>,
)

/**
 * Keeps one captured baseline and its executable catalog alive across suspension.
 *
 * Staged read views overlay this baseline without saving changes. Close the lease after all readers finish;
 * creating a staged view does not independently retain its catalog.
 */
interface AuthoringLease : AutoCloseable {
    val root: AuthoringView

    fun originalView(): AuthoredReadView

    fun stagedView(
        upsertedResources: Map<ResourceId, AuthoringRecord>,
        removedResources: Set<ResourceId> = emptySet(),
    ): AuthoredReadView
}

sealed interface AuthoredReadView {
    val original: AuthoringView
    val resources: Map<ResourceId, AuthoringRecord>
    val links: Map<LinkOccurrenceId, LinkOccurrence>
    val readContext: ReadContext

    class Original internal constructor(
        override val original: AuthoringView,
    ) : AuthoredReadView {
        override val resources get() = original.resources
        override val links get() = original.links
        override val readContext get() = original.readContext

        internal fun linkSlice(resource: ResourceId) = original.linkSlice(resource)

        internal fun judged(resource: ResourceId) = original.judged(resource)

        internal val projection get() = original.projection

        internal val binds get() = original.binds
    }

    class Staged internal constructor(
        override val original: AuthoringView,
        override val resources: Map<ResourceId, AuthoringRecord>,
        findLinks: () -> Map<LinkOccurrenceId, LinkOccurrence>,
    ) : AuthoredReadView {
        override val links by lazy(findLinks)
        override val readContext = ReadContext(original.catalog.generation)
        internal val binds by lazy { ViewBinds(this) }

        /** What [resources] declare and what binds compute over them. */
        internal val content by lazy { contentTypesOf(resources::get, binds.origin) }

        /** The code catalog plus [content]. */
        internal val catalog by lazy { ViewCatalogLease(original.catalog.code, content) }
        private val slices by lazy { links.values.slices() }
        private val judgements = JudgedSlices { resource -> CapturedAuthoringReads(this).judge(resource, linkSlice(resource)) }

        internal fun linkSlice(resource: ResourceId) = slices[resource] ?: LinkSlice.EMPTY

        internal fun judged(resource: ResourceId) = judgements[resource]

        internal val projection by lazy { slices.keys.map(::judged).fold() }
    }

    /** A request owned staged graph whose evidence remains attached to its immutable baseline. */
    class Working internal constructor(
        override val original: AuthoringView,
    ) : AuthoredReadView {
        override var resources: Map<ResourceId, AuthoringRecord> = original.resources
            private set
        private var cachedLinks: Map<LinkOccurrenceId, LinkOccurrence>? = original.links
        override val links: Map<LinkOccurrenceId, LinkOccurrence>
            get() = cachedLinks ?: discoverLinks(resources).immutableMapCopy().also { cachedLinks = it }
        override val readContext = original.readContext
        private var derived: Derived? = null
        private var revisionBinds: ViewBinds? = null

        /**
         * Counts the staged writes applied so far. A writer may replace the graph with the same map instance it
         * mutated, so readers caching derived facts key them on this counter rather than on map identity.
         */
        var revision: Long = 0
            private set

        internal fun linkSlice(resource: ResourceId) = derived().slices[resource] ?: LinkSlice.EMPTY

        internal fun judged(resource: ResourceId) = derived().judgements[resource]

        internal val projection: ProjectionResult get() = derived().projection

        /** What binds compute over this view at its current revision. */
        internal val binds: ViewBinds get() = revisionBinds ?: ViewBinds(this).also { revisionBinds = it }

        fun replace(next: Map<ResourceId, AuthoringRecord>) {
            resources = next
            cachedLinks = null
            derived = null
            revisionBinds = null
            revision++
        }

        private fun derived(): Derived = derived ?: Derived().also { derived = it }

        /** What this view derives from its links, built on first read after each replace. */
        private inner class Derived {
            val slices = links.values.slices()
            val judgements = JudgedSlices { resource -> CapturedAuthoringReads(this@Working).judge(resource, linkSlice(resource)) }
            val projection by lazy { slices.keys.map(::judged).fold() }
        }
    }
}

/** [resource]'s stored links in this view. */
internal fun AuthoredReadView.linkSlice(resource: ResourceId): LinkSlice =
    when (this) {
        is AuthoredReadView.Original -> linkSlice(resource)
        is AuthoredReadView.Staged -> linkSlice(resource)
        is AuthoredReadView.Working -> linkSlice(resource)
    }

/** What binds compute over this view. */
internal val AuthoredReadView.binds: ViewBinds
    get() =
        when (this) {
            is AuthoredReadView.Original -> binds
            is AuthoredReadView.Staged -> binds
            is AuthoredReadView.Working -> binds
        }

/** [resource]'s slice judged once per view with a plain reader over it. */
internal fun AuthoredReadView.judged(resource: ResourceId): ResourceProjection =
    when (this) {
        is AuthoredReadView.Original -> judged(resource)
        is AuthoredReadView.Staged -> judged(resource)
        is AuthoredReadView.Working -> judged(resource)
    }

/** Every judged slice of this view folded together, built lazily. */
internal val AuthoredReadView.projection: ProjectionResult
    get() =
        when (this) {
            is AuthoredReadView.Original -> projection
            is AuthoredReadView.Staged -> projection
            is AuthoredReadView.Working -> projection
        }

/**
 * Owns the current saved authoring view and retains retired views while readers still lease them.
 *
 * Repository admission prepares and installs replacement views here after coordinating persistent writes.
 * [changes] is an invalidation signal, so consumers capture current state rather than treating its counter
 * as a database revision. Invalidated storage reloads on the next read or capture. Store operations are
 * serialized internally; the repository owns serialization across a complete edit admission and persistence.
 *
 * The store owns the [graph] realm queries run on, and advances it inside [install], so an installed view and the
 * graph's revision change together.
 */
interface AuthoringViewStore : AutoCloseable {
    /** Signals installed or invalidated saved input. Readers still capture a retained view. */
    val changes: StateFlow<Long>

    /** The query graph over the current view. */
    val graph: AuthoringGraph

    fun <T> read(block: (AuthoringView) -> T): T

    fun capture(): AuthoringLease

    fun retain(context: ReadContext): AuthoringLease

    /**
     * A lease on the current view and graph reads pinned to it, taken together, counting their work on [work]. The
     * view's catalog stays open with the lease.
     */
    fun pin(work: GraphWork): PinnedReads

    /**
     * The graph that reads exactly [view] for its whole life ([AuthoringView.fork]): a fork of the live graph, taken when
     * first needed, that no commit makes stale; for a view of another catalog generation, or once the live graph was reset
     * to another catalog, a graph of its own. Forking takes the live graph's bookkeeping in constant time and marks what
     * the view changed; reads of the graph count their work on the work they are pinned with.
     */
    fun forkAt(view: AuthoringView): AuthoringGraph

    fun prepare(delta: AuthoringViewDelta): AuthoringView

    fun install(view: AuthoringView)

    fun invalidate(reload: () -> AuthoringSeed)

    /** Records what [operation]'s reads of this store's graphs did; [counting] records every operation's work here. */
    fun record(
        operation: GraphOperation,
        work: GraphWork,
    )

    /** Whether the work [counting] makes lists the keys it recomputed, for a recorder that reads them. */
    val listsKeys: Boolean
}

/** Runs [block] on a fresh [GraphWork] and records what it counted under [operation], also when [block] fails. */
inline fun <T> AuthoringViewStore.counting(
    operation: GraphOperation,
    block: (GraphWork) -> T,
): T = GraphWork.counted({ record(operation, it) }, listsKeys, block)

/**
 * The view store of one realm. [services] are what every query reads besides the view, and [recorder] receives what
 * each operation's graph reads did, with the keys they recomputed when it asks for them.
 */
class InMemoryAuthoringViewStore(
    catalog: AuthoringCatalogLease,
    seed: AuthoringSeed,
    private val services: RealmServices = RealmServices(),
    private val recorder: GraphWorkRecorder,
) : AuthoringViewStore {
    private val lock = Any()
    private val changed = MutableStateFlow(0L)
    override val changes: StateFlow<Long> = changed.asStateFlow()
    private val roots = IdentityHashMap<ReadContext, RootRetention>()
    private var closed = false
    private var reload: (() -> AuthoringSeed)? = null

    /** Names in the current view come from the live graph, and in any other view, or once a commit overtook a read, from the view's own graph. */
    private val answers =
        object : ViewAnswers {
            override fun <T> reading(
                view: AuthoringView,
                work: GraphWork,
                block: (RealmReads) -> T,
            ): T {
                val live = synchronized(lock) { if (current.root === view) graph.pin(work) else null }
                if (live != null) {
                    try {
                        return block(live)
                    } catch (overtaken: StaleRevision) {
                        // Another pin [block] holds went stale, not this one: that one's owner answers for it.
                        if (live.revision == graph.revision) throw overtaken
                    }
                }
                val own = forkAt(view)
                return try {
                    block(own.pin(work))
                } catch (reset: StaleRevision) {
                    if (!own.stale) throw reset
                    // The live graph was reset to another catalog while the fork read, so the view now has a graph of its
                    // own, which has no base to be reset: this runs once at most.
                    block(forkAt(view).pin(work))
                }
            }

            override fun isCurrent(view: AuthoringView): Boolean = synchronized(lock) { current.root === view }

            override fun <T> counting(
                operation: GraphOperation,
                block: (GraphWork) -> T,
            ): T = this@InMemoryAuthoringViewStore.counting(operation, block)

            override fun nameAt(
                view: AuthoringView,
                at: ValueLocation,
                name: String,
                work: GraphWork,
            ): List<ResourceId> = reading(view, work) { it.read(services.names.at(at, name)) }

            override fun onCycle(
                view: AuthoringView,
                resource: ResourceId,
                relation: RelationId,
                work: GraphWork,
            ): Boolean = reading(view, work) { it.read(OnCycle(resource, relation)) }
        }
    private var current = createRoot(catalog, seed.resources).also { roots[it.root.readContext] = it }
    override val graph: AuthoringGraph = TrackedGraph(RealmEnvironment(current.root, services))

    override fun <T> read(block: (AuthoringView) -> T): T =
        synchronized(lock) {
            ensureOpen()
            ensureCurrent()
            block(current.root)
        }

    override fun capture(): AuthoringLease =
        synchronized(lock) {
            ensureOpen()
            ensureCurrent()
            retain(current)
        }

    override fun retain(context: ReadContext): AuthoringLease =
        synchronized(lock) {
            ensureOpen()
            retain(requireNotNull(roots[context]) { "The original read view is no longer retained." })
        }

    override fun pin(work: GraphWork): PinnedReads =
        synchronized(lock) {
            ensureOpen()
            ensureCurrent()
            PinnedReads(retain(current), graph.pin(work))
        }

    override fun forkAt(view: AuthoringView): AuthoringGraph =
        synchronized(lock) {
            val otherGeneration = view.catalog.generation != current.root.catalog.generation
            // One graph per view for its whole life: a fork keeps answering its view whatever commits since, so what the
            // view computed is never thrown away. Only a reset of the live graph ends a fork, and a reset means another
            // catalog, so the view then gets a graph of its own, which shares nothing with the live graph.
            view.fork
                .get()
                ?.takeUnless { it.stale }
                ?.let { return@synchronized it }
            val environment = RealmEnvironment(view, services)
            if (otherGeneration) {
                TrackedGraph(environment)
            } else {
                graph.fork(environment, view.changesFrom(current.root))
            }.also(view.fork::set)
        }

    override fun prepare(delta: AuthoringViewDelta): AuthoringView =
        read { before ->
            if (delta.catalog != null) {
                require(
                    delta.upsertedResources.keys
                        .intersect(delta.removedResources)
                        .isEmpty(),
                )
                createRoot(delta.catalog.retain(), before.resources + delta.upsertedResources - delta.removedResources).root
            } else {
                before.derived(delta.upsertedResources, delta.removedResources, before.catalog.retain())
            }
        }

    override fun install(view: AuthoringView) =
        synchronized(lock) {
            ensureOpen()
            require(view.readContext !in roots) { "The read view is already installed." }
            val before = current
            current = RootRetention(view)
            roots[view.readContext] = current
            before.current = false
            prune(before)
            val environment = RealmEnvironment(view, services)
            val fork = view.fork.get()
            if (view.catalog.generation != before.root.catalog.generation) {
                graph.reset(environment)
            } else {
                counting(GraphOperation.VIEW_INSTALL) { work ->
                    if (fork?.let { graph.merge(it, work) } != true) graph.advance(environment, view.changesFrom(before.root), work)
                }
            }
            changed.value += 1
        }

    override fun close() {
        synchronized(lock) {
            if (closed) return@synchronized
            closed = true
            roots.values.toList().forEach {
                it.current = false
                prune(it)
            }
        }
    }

    override fun record(
        operation: GraphOperation,
        work: GraphWork,
    ) = recorder.record(operation, work)

    override val listsKeys: Boolean get() = recorder.listsKeys

    override fun invalidate(reload: () -> AuthoringSeed) =
        synchronized(lock) {
            ensureOpen()
            this.reload = reload
            changed.value += 1
        }

    private fun ensureCurrent() {
        val loader = reload ?: return
        val seed = loader()
        val replacement = createRoot(current.root.catalog.retain(), seed.resources)
        install(replacement.root)
        reload = null
    }

    /**
     * The view [before] becomes with [delta]: its links and slices follow from [before]'s, so every record and slice
     * the change did not touch keeps its identity, which is how install finds what changed.
     */
    private fun createRoot(
        catalog: AuthoringCatalogLease,
        resources: Map<ResourceId, AuthoringRecord>,
    ): RootRetention {
        try {
            val immutable = immutableResources(resources)
            return RootRetention(
                viewOver(catalog, immutable) { viewCatalog ->
                    AuthoringView(viewCatalog, immutable, discoverLinks(immutable).immutableMapCopy(), answers = answers)
                },
            )
        } catch (failure: Throwable) {
            catalog.closeAfter(failure)
            throw failure
        }
    }

    private fun retain(retention: RootRetention): AuthoringLease {
        retention.leases++
        return DefaultAuthoringLease(retention.root) {
            synchronized(lock) {
                check(retention.leases > 0)
                retention.leases--
                prune(retention)
            }
        }
    }

    private fun prune(retention: RootRetention) {
        if (retention.current || retention.leases != 0) return
        roots.remove(retention.root.readContext)
        retention.root.catalog.close()
    }

    private fun ensureOpen() = check(!closed) { "The authoring view store is closed." }

    private class RootRetention(
        val root: AuthoringView,
        var current: Boolean = true,
        var leases: Int = 0,
    )
}

private fun AuthoringCatalogLease.closeAfter(failure: Throwable) = listOf(this).closeAll(failure)

private class DefaultAuthoringLease(
    override val root: AuthoringView,
    private val release: () -> Unit,
) : AuthoringLease {
    private val closed = AtomicBoolean()

    override fun originalView(): AuthoredReadView = AuthoredReadView.Original(root)

    override fun stagedView(
        upsertedResources: Map<ResourceId, AuthoringRecord>,
        removedResources: Set<ResourceId>,
    ): AuthoredReadView {
        check(!closed.get()) { "The original read view lease is closed." }
        require(upsertedResources.keys.intersect(removedResources).isEmpty())
        val resources = immutableResources(root.resources + upsertedResources - removedResources)
        return root.staged(resources)
    }

    override fun close() {
        if (closed.compareAndSet(false, true)) release()
    }
}

/**
 * This view with the records of [upserts] replaced and [removed] gone, over [catalog]: its links and slices are this
 * view's, rebuilt only for the changed holders and the ends of their old and new links, and it answers through this
 * view's store. On failure it closes [catalog] unless that is this view's own.
 */
internal fun AuthoringView.derived(
    upserts: Map<ResourceId, AuthoringRecord>,
    removed: Set<ResourceId>,
    catalog: AuthoringCatalogLease,
    observationId: String = UUID.randomUUID().toString(),
): AuthoringView {
    try {
        require(upserts.keys.intersect(removed).isEmpty()) { "A view cannot replace and remove the same resource" }
        val holders = upserts.keys + removed
        val dropped = holders.flatMap { linkSlice(it).own }
        val added = ResourceValueMapper.discover(upserts)
        val links = (this.links - dropped.map(LinkOccurrence::id).toSet() + added.associateBy(LinkOccurrence::id)).immutableMapCopy()
        val slices = linkSlices.after(holders, added).immutableMapCopy()
        val resources = (this.resources + upserts - removed).immutableMapCopy()
        return viewOver(catalog, resources) { viewCatalog ->
            AuthoringView(viewCatalog, resources, links, observationId, linkSlices = slices, answers = answers)
        }
    } catch (
        // Any failure releases the catalog this view would have held, and the caller still sees it.
        @Suppress("TooGenericExceptionCaught") failure: Throwable,
    ) {
        if (catalog !== this.catalog) catalog.closeAfter(failure)
        throw failure
    }
}

/**
 * The view [build] makes from a catalog over [resources] whose binds are that same view's. A view needs its catalog to
 * exist, and its binds need the view, so the catalog asks for the view only when a bind first runs.
 */
private fun viewOver(
    catalog: AuthoringCatalogLease,
    resources: Map<ResourceId, AuthoringRecord>,
    build: (ViewCatalogLease) -> AuthoringView,
): AuthoringView {
    lateinit var view: AuthoringView
    view = build(catalog.over(resources) { owner, key -> view.binds.origin.derived(owner, key) })
    return view
}

private fun discoverLinks(resources: Map<ResourceId, AuthoringRecord>): Map<LinkOccurrenceId, LinkOccurrence> =
    ResourceValueMapper
        .discover(resources)
        .associateBy(LinkOccurrence::id)

private fun immutableResources(resources: Map<ResourceId, AuthoringRecord>): Map<ResourceId, AuthoringRecord> = resources.immutableMapCopy()

internal val RESOURCE_SELECTION_INPUT: InputIdentity = InputIdentity.Selection(SelectionId(value = "realm.resources"))
