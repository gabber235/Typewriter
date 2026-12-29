package com.typewritermc.realm.authoring

import com.typewritermc.authoring.ReadContext
import com.typewritermc.authoring.edit.AuthoringBaseline
import com.typewritermc.authoring.edit.AuthoringFacts
import com.typewritermc.authoring.edit.CapturedAuthoringFacts
import com.typewritermc.authoring.edit.LinkReader
import com.typewritermc.authoring.edit.ResourceValueMapper
import com.typewritermc.authoring.edit.expectations
import com.typewritermc.authoring.edit.projectionKey
import com.typewritermc.authoring.edit.sortedByKeyOnce
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.graph.GraphLimits
import com.typewritermc.formula.graph.GraphWork
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.StaleRevision
import com.typewritermc.formula.graph.TrackedGraph
import com.typewritermc.loader.api.EngineCoverage
import com.typewritermc.realm.catalog.AuthoringCatalogLease
import com.typewritermc.realm.catalog.ViewCatalogLease
import com.typewritermc.realm.catalog.code
import com.typewritermc.realm.catalog.over
import com.typewritermc.services.libs.utils.closeAll
import kotlinx.collections.immutable.mutate
import kotlinx.collections.immutable.toPersistentMap
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import skirout.editor.v1.authoring.LinkOccurrence
import skirout.editor.v1.authoring.LinkOccurrenceId
import skirout.editor.v1.authoring_facts.LinkProjection
import skirout.editor.v1.checking.MissedOutput
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.RelationId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.util.IdentityHashMap
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference

/**
 * Captures saved resources and their catalog as the baseline for one authoring observation.
 *
 * Links and graph projections are derived from the captured fields. The view store owns catalog retention;
 * callers needing the view beyond a synchronous read hold an [AuthoringLease]. Operation overlays can share
 * the observation identity while carrying request local values, without installing them as saved state.
 */
@Suppress("LongParameterList") // Each thing one view captured.
class AuthoringView internal constructor(
    override val catalog: AuthoringCatalogLease,
    override val resources: Map<ResourceId, AuthoringRecord>,
    /** This view's stored links and their slices, made on first need. */
    internal val linkIndex: StoredLinkIndex,
    /** Identifies this saved view until replacement, including across state transfer chunks. */
    val observationId: String =
        UUID
            .randomUUID()
            .toString(),
    /** What names mean in this view and which resources sit on a cycle; only a view of the realm's store can say. */
    internal val answers: ViewAnswers = ViewAnswers.NONE,
    /**
     * Which entry types no engine of the realm runs, and why, as the realm's deployment last said. It changes only by an
     * installed view, like the catalog, so a commit reply and the checks it judges read one coverage.
     */
    val coverage: EngineCoverage = EngineCoverage.UNKNOWN,
    /** What the realm knows about its game servers. Like [coverage] it changes only by an installed view. */
    val servers: ServerKnowledge = ServerKnowledge.UNKNOWN,
) : AuthoringBaseline<AuthoringView> {
    internal constructor(
        catalog: AuthoringCatalogLease,
        resources: Map<ResourceId, AuthoringRecord>,
        links: Map<LinkOccurrenceId, LinkOccurrence>,
        observationId: String = UUID.randomUUID().toString(),
        answers: ViewAnswers = ViewAnswers.NONE,
        coverage: EngineCoverage = EngineCoverage.UNKNOWN,
        servers: ServerKnowledge = ServerKnowledge.UNKNOWN,
    ) : this(catalog, resources, StoredLinkIndex.of(links), observationId, answers, coverage, servers)

    val links: Map<LinkOccurrenceId, LinkOccurrence> get() = linkIndex.made.links

    /** Each resource's stored links. A view prepared from another shares every slice its change did not touch. */
    internal val linkSlices: Map<ResourceId, LinkSlice> get() = linkIndex.made.slices

    override val readContext = ReadContext(catalog.generation)

    /** Where [searchTexts] comes from: a view prepared from another shares the text its change did not touch. */
    internal val preparedText = PreparedText(resources)

    /**
     * What a search compares of each resource, unsaved edits included, prepared on first need. The first search of a
     * saved view reads every resource, so read this from a captured view, never while holding the view store.
     */
    internal val searchTexts: Map<ResourceId, SearchText> by lazy(LazyThreadSafetyMode.PUBLICATION) { prepareSearchTexts() }

    internal fun linkSlice(resource: ResourceId): LinkSlice = linkSlices[resource] ?: LinkSlice.EMPTY

    /**
     * This view's facts: what edit expectations compare, which never ask what a name means. Its links are the graph's
     * judgements at one node ([linksAtEnd]), read through [read], so reading one node's links judges only that node.
     */
    override val facts: AuthoringFacts by lazy {
        CapturedAuthoringFacts(resources, catalog.code.checked) { resource, contract, direction ->
            read { reads -> with(reads) { linksAtEnd(resource, contract, direction) }.toCollection(linkedSetOf()) }
        }
    }

    /** Runs [block] on reads of this view's graph ([ViewAnswers.reading]), counting its work as a [GraphOperation.VIEW_READ]. */
    internal fun <T> read(block: (RealmReads) -> T): T =
        answers.counting(GraphOperation.VIEW_READ) { work -> answers.reading(this, work, block) }

    /** Every judged link of this view, each once in projection order, counting the graph work on [work]. */
    internal fun linkProjections(work: GraphWork): List<LinkProjection> =
        answers.reading(this, work) { reads -> reads.read(JudgedLinks).total.values }.distinct().sortedByKeyOnce(::projectionKey)

    /**
     * Every judged link with one of [resources] at either end, each once in projection order, counting the graph work on
     * [work]. It reads the links at those resources and no other.
     */
    internal fun linkProjections(
        resources: Set<ResourceId>,
        work: GraphWork,
    ): List<LinkProjection> {
        if (resources.isEmpty()) return emptyList()
        return answers
            .reading(this, work) { reads -> with(reads) { resources.flatMap { judgedLinksAt(it) } } }
            .distinct()
            .sortedByKeyOnce(::projectionKey)
    }

    /** What names mean in this view and which resources sit on a cycle, counting the graph work of each answer on [work]. */
    internal fun answering(work: GraphWork): GraphAnswers = GraphAnswers(this, work)

    override fun <T> links(
        work: GraphWork,
        block: (LinkReader) -> T,
    ): T =
        answers.reading(this, work) { reads ->
            block(LinkReader { resource, endpoints -> with(reads) { judgementsAt(resource, endpoints) }.projections(resource) })
        }

    override fun <T> preparing(block: (GraphWork) -> T): T = answers.counting(GraphOperation.PREPARATION, block)

    /**
     * The graph that reads this view, made on first need and kept for the view's whole life: names judged here, binding
     * over it and capture evaluation share it, so nothing the view computed is ever computed again for it. For a view of
     * the live graph's catalog generation it is a fork of the live graph, which keeps answering the view whatever commits
     * since, and installing this view merges it into the live graph when the live graph is still where the fork was made.
     * For a view of another generation, or once the live graph was reset to another catalog, it is a graph of its own
     * that shares nothing with the live graph and that nothing makes stale.
     */
    internal val fork = AtomicReference<AuthoringGraph?>()

    /** The chain of staged views this view belongs to, when [next] made it; see [StagedGraph]. */
    internal val staging = AtomicReference<StagedGraph?>()

    /**
     * The staged state that follows this view: this view with the records of [upserts] replaced and [removed] gone, as
     * one operation's next staged write leaves it. It holds no catalog lease of its own, so it lives as long as the lease
     * of the saved view it was staged from. Views staged one from the other share one graph, which advances with each
     * staged write a read needs ([StagedGraph]), so what one staged write costs does not grow with the writes before it.
     */
    override fun next(
        upserts: Map<ResourceId, AuthoringRecord>,
        removed: Set<ResourceId>,
    ): AuthoringView {
        if (upserts.isEmpty() && removed.isEmpty()) return this
        val next = derived(upserts, removed, catalog)
        val chain =
            staging.get()?.takeIf { it.follow(this, next, upserts.keys + removed) } ?: StagedGraph(this, next, upserts.keys + removed)
        next.staging.set(chain)
        return next
    }
}

/**
 * One graph that reads the latest of a chain of staged views, each [AuthoringView.next] of the one before, starting at
 * [base]: it forks [base]'s graph when a staged view is first read, and then advances by what the writes staged since
 * changed, so an operation's staged writes cost what they change and nothing more. Only the latest view of the chain
 * reads through it; staging from an earlier view starts a chain of its own, forked from that view's graph.
 */
internal class StagedGraph(
    val base: AuthoringView,
    latest: AuthoringView,
    touched: Set<ResourceId>,
) {
    /** The view staged last; the only one [graph] may read. */
    var latest: AuthoringView = latest
        private set

    /** The graph, at the view [at], or null before any staged view was read. */
    var graph: AuthoringGraph? = null
    var at: AuthoringView? = null

    /** The resources a staged write changed since [at], or since [base] while there is no graph. */
    val since: MutableSet<ResourceId> = touched.toMutableSet()

    /** The resources a staged write changed since [base], to fork again when a reset of the live graph ended [graph]. */
    val sinceBase: MutableSet<ResourceId> = touched.toMutableSet()

    /** Makes [next], staged from [view], the latest of this chain, unless [view] is no longer its latest. */
    @Synchronized
    fun follow(
        view: AuthoringView,
        next: AuthoringView,
        touched: Set<ResourceId>,
    ): Boolean {
        if (latest !== view) return false
        latest = next
        since += touched
        sinceBase += touched
        return true
    }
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
        book: String?,
        work: GraphWork,
    ): List<ResourceId>?

    fun onCycle(
        view: AuthoringView,
        resource: ResourceId,
        relation: RelationId,
        work: GraphWork,
    ): Boolean

    /** What the formulas at [place] of [entry] can read of the entries a chain passes. */
    fun outputsAt(
        view: AuthoringView,
        entry: ResourceId,
        place: FormulaPlace,
        work: GraphWork,
    ): List<FormulaOutput>

    /** What each link of [entry] does not bring, though an entry further on reads it. */
    fun missedAlong(
        view: AuthoringView,
        entry: ResourceId,
        work: GraphWork,
    ): List<MissedOutput>

    /** Where the value naming [resource] gives sits, as its hooks export it, or null when naming it gives a reference. */
    fun exportOf(
        view: AuthoringView,
        resource: ResourceId,
        work: GraphWork,
    ): CompiledExport?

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
                    book: String?,
                    work: GraphWork,
                ): List<ResourceId>? = throw IllegalStateException("Only a view of the realm's store can judge what a name means.")

                override fun onCycle(
                    view: AuthoringView,
                    resource: ResourceId,
                    relation: RelationId,
                    work: GraphWork,
                ): Boolean = throw IllegalStateException("Only a view of the realm's store can judge whether a resource sits on a cycle.")

                override fun outputsAt(
                    view: AuthoringView,
                    entry: ResourceId,
                    place: FormulaPlace,
                    work: GraphWork,
                ): List<FormulaOutput> = throw IllegalStateException("Only a view of the realm's store can say what chains bring along.")

                override fun missedAlong(
                    view: AuthoringView,
                    entry: ResourceId,
                    work: GraphWork,
                ): List<MissedOutput> = throw IllegalStateException("Only a view of the realm's store can say what links do not bring.")

                override fun exportOf(
                    view: AuthoringView,
                    resource: ResourceId,
                    work: GraphWork,
                ): CompiledExport? = throw IllegalStateException("Only a view of the realm's store can say what a resource exports.")
            }
    }
}

data class AuthoringViewDelta(
    val upsertedResources: Map<ResourceId, AuthoringRecord> = emptyMap(),
    val removedResources: Set<ResourceId> = emptySet(),
    val catalog: AuthoringCatalogLease? = null,
    /** The engine coverage the next view holds, or null to keep the current one. */
    val coverage: EngineCoverage? = null,
    /** What the next view knows about the game servers, or null to keep what this one knows. */
    val servers: ServerKnowledge? = null,
)

data class AuthoringSeed(
    val resources: Map<ResourceId, AuthoringRecord>,
)

/**
 * Keeps one captured baseline and its executable catalog alive across suspension. Views staged from it
 * ([AuthoringView.next]) hold no lease of their own and live as long as this one. Close the lease after all readers finish.
 */
interface AuthoringLease : AutoCloseable {
    val root: AuthoringView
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
 * The view store of one realm. [services] are what every query reads besides the view, [recorder] receives what
 * each operation's graph reads did, with the keys they recomputed when it asks for them, and [graphLimits] bound the
 * live graph and every graph made for a view.
 */
class InMemoryAuthoringViewStore(
    catalog: AuthoringCatalogLease,
    seed: AuthoringSeed,
    private val services: RealmServices,
    private val recorder: GraphWorkRecorder,
    private val graphLimits: GraphLimits = GraphLimits(),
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
                val own = graphFor(view, work)
                return try {
                    block(own.pin(work))
                } catch (reset: StaleRevision) {
                    if (!own.stale) throw reset
                    // The live graph was reset to another catalog while the fork read, so the view now has a graph of its
                    // own, which has no base to be reset: this runs once at most.
                    block(graphFor(view, work).pin(work))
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
                book: String?,
                work: GraphWork,
            ): List<ResourceId>? = reading(view, work) { it.read(services.names.at(at, name, book)) }

            override fun onCycle(
                view: AuthoringView,
                resource: ResourceId,
                relation: RelationId,
                work: GraphWork,
            ): Boolean = reading(view, work) { it.read(OnCycle(resource, relation)) }

            override fun outputsAt(
                view: AuthoringView,
                entry: ResourceId,
                place: FormulaPlace,
                work: GraphWork,
            ): List<FormulaOutput> = reading(view, work) { services.values.of(it).outputs(entry, place) }

            override fun missedAlong(
                view: AuthoringView,
                entry: ResourceId,
                work: GraphWork,
            ): List<MissedOutput> = reading(view, work) { it.read(services.values.missedAlong(entry)) }

            override fun exportOf(
                view: AuthoringView,
                resource: ResourceId,
                work: GraphWork,
            ): CompiledExport? = reading(view, work) { services.values.of(it).exportOf(resource) }
        }
    private var current = createRoot(catalog, seed.resources).also { roots[it.root.readContext] = it }
    override val graph: AuthoringGraph = TrackedGraph(RealmEnvironment(current.root, services), graphLimits)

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

    override fun forkAt(view: AuthoringView): AuthoringGraph = graphFor(view, null)

    /** [forkAt], counting on [work], when given, what making or advancing the graph marks. */
    private fun graphFor(
        view: AuthoringView,
        work: GraphWork?,
    ): AuthoringGraph {
        view.staging.get()?.let { chain -> stagedGraph(chain, view, work)?.let { return it } }
        return synchronized(lock) {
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
                TrackedGraph(environment, graphLimits)
            } else {
                graph.forkCounting(environment, view.changesFrom(current.root), work)
            }.also(view.fork::set)
        }
    }

    /**
     * The graph of [chain] at [view], its latest staged view: a fork of the chain base's graph on the first read, then the
     * same graph advanced by what the writes staged since changed. Null when [view] is not the latest, so it forks alone.
     */
    private fun stagedGraph(
        chain: StagedGraph,
        view: AuthoringView,
        work: GraphWork?,
    ): AuthoringGraph? =
        synchronized(chain) {
            if (chain.latest !== view) return null
            val environment = RealmEnvironment(view, services)
            val graph = chain.graph?.takeUnless { it.stale }
            when {
                graph == null -> {
                    chain.graph = graphFor(chain.base, work).forkCounting(environment, view.changesAmong(chain.base, chain.sinceBase), work)
                }

                chain.at !== view -> {
                    val changes = view.changesAmong(checkNotNull(chain.at), chain.since)
                    if (work == null) graph.advance(environment, changes) else graph.advance(environment, changes, work)
                }
            }
            chain.at = view
            chain.since.clear()
            chain.graph
        }

    override fun prepare(delta: AuthoringViewDelta): AuthoringView =
        read { before ->
            if (delta.catalog != null) {
                require(
                    delta.upsertedResources.keys
                        .intersect(delta.removedResources)
                        .isEmpty(),
                )
                createRoot(
                    delta.catalog.retain(),
                    before.resources + delta.upsertedResources - delta.removedResources,
                    delta.coverage ?: before.coverage,
                    delta.servers ?: before.servers,
                ).root
            } else {
                before.derived(
                    delta.upsertedResources,
                    delta.removedResources,
                    before.catalog.retain(),
                    coverage = delta.coverage ?: before.coverage,
                    servers = delta.servers ?: before.servers,
                )
            }
        }

    override fun install(view: AuthoringView) =
        synchronized(lock) {
            ensureOpen()
            require(view.readContext !in roots) { "The read view is already installed." }
            val before = current
            current = RootRetention(view)
            roots[view.readContext] = current
            view.preparedText.install()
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
        val replacement = createRoot(current.root.catalog.retain(), seed.resources, current.root.coverage, current.root.servers)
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
        coverage: EngineCoverage = EngineCoverage.UNKNOWN,
        servers: ServerKnowledge = ServerKnowledge.UNKNOWN,
    ): RootRetention {
        try {
            val immutable = immutableResources(resources)
            return RootRetention(
                viewOver(catalog, immutable) { viewCatalog ->
                    AuthoringView(
                        viewCatalog,
                        immutable,
                        discoverLinks(immutable).toPersistentMap(),
                        answers = answers,
                        coverage = coverage,
                        servers = servers,
                    )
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

/** [TrackedGraph.fork], counting on [work] when given. */
private fun AuthoringGraph.forkCounting(
    environment: RealmEnvironment,
    changes: Set<InputKey<RealmEnvironment, *>>,
    work: GraphWork?,
): AuthoringGraph = if (work == null) fork(environment, changes) else fork(environment, changes, work)

private fun AuthoringCatalogLease.closeAfter(failure: Throwable) = listOf(this).closeAll(failure)

private class DefaultAuthoringLease(
    override val root: AuthoringView,
    private val release: () -> Unit,
) : AuthoringLease {
    private val closed = AtomicBoolean()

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
    coverage: EngineCoverage = this.coverage,
    servers: ServerKnowledge = this.servers,
): AuthoringView {
    try {
        require(upserts.keys.intersect(removed).isEmpty()) { "A view cannot replace and remove the same resource" }
        // Persistent maps and links made on first read, so a derived view costs what it changes, not the size of the realm.
        val resources =
            this.resources.toPersistentMap().mutate { resources ->
                resources.putAll(upserts)
                removed.forEach(resources::remove)
            }
        return viewOver(catalog, resources) { viewCatalog ->
            val changed = upserts.keys + removed
            AuthoringView(viewCatalog, resources, linkIndex.after(changed, resources), observationId, answers, coverage, servers)
                .also { it.preparedText.follow(preparedText, changed) }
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
 * The view [build] makes from a catalog over [resources] whose binds are that same view's, answered by the view's graph.
 * A view needs its catalog to exist, and its binds need the view, so the catalog asks for the view only when a bind first
 * runs.
 */
private fun viewOver(
    catalog: AuthoringCatalogLease,
    resources: Map<ResourceId, AuthoringRecord>,
    build: (ViewCatalogLease) -> AuthoringView,
): AuthoringView {
    lateinit var view: AuthoringView
    view = build(catalog.over(resources) { owner, key -> view.read { it.read(DerivedTypeOf(owner, key)) } })
    return view
}

/**
 * A view's stored links and their slices. A derived view makes them on first need from the nearest view before it that
 * made its own, rebuilding only the records written since, so a chain of staged views that nobody reads links of costs
 * nothing, and one read costs what the writes since changed.
 */
internal class StoredLinkIndex private constructor(
    made: Made?,
    @Volatile private var parent: StoredLinkIndex?,
    private val holders: Set<ResourceId>,
    private val resources: Map<ResourceId, AuthoringRecord>,
) {
    /** The links by occurrence and the slices by resource. */
    class Made(
        val links: Map<LinkOccurrenceId, LinkOccurrence>,
        val slices: Map<ResourceId, LinkSlice>,
    )

    @Volatile
    private var known: Made? = made

    val made: Made get() =
        known ?: synchronized(this) {
            known ?: make().also {
                known = it
                parent = null
            }
        }

    /** The index of the view whose [holders] were written to give [resources]. */
    fun after(
        holders: Set<ResourceId>,
        resources: Map<ResourceId, AuthoringRecord>,
    ): StoredLinkIndex = StoredLinkIndex(null, this, holders, resources)

    /** Walks up to the nearest index that made its own and rebuilds the slices of every holder written since, once. */
    private fun make(): Made {
        val written = HashSet(holders)
        var ancestor = checkNotNull(parent)
        while (true) {
            ancestor.known?.let { return rebuilt(it, written) }
            // An ancestor that made its own meanwhile dropped its parent: the next pass reads what it made.
            val above = ancestor.parent ?: continue
            written += ancestor.holders
            ancestor = above
        }
    }

    /** [base] with the links of the [written] records as [resources] holds them. */
    private fun rebuilt(
        base: Made,
        written: Set<ResourceId>,
    ): Made {
        val added = ResourceValueMapper.discover(written.mapNotNull { id -> resources[id]?.let { id to it } }.toMap())
        val links =
            base.links.toPersistentMap().mutate { links ->
                written.forEach { holder ->
                    base.slices[holder]
                        ?.own
                        .orEmpty()
                        .forEach { links.remove(it.id) }
                }
                added.forEach { links[it.id] = it }
            }
        return Made(links, base.slices.after(written, added))
    }

    companion object {
        fun of(links: Map<LinkOccurrenceId, LinkOccurrence>): StoredLinkIndex =
            StoredLinkIndex(Made(links, links.values.slices()), null, emptySet(), emptyMap())
    }
}

private fun discoverLinks(resources: Map<ResourceId, AuthoringRecord>): Map<LinkOccurrenceId, LinkOccurrence> =
    ResourceValueMapper
        .discover(resources)
        .associateBy(LinkOccurrence::id)

private fun immutableResources(resources: Map<ResourceId, AuthoringRecord>): Map<ResourceId, AuthoringRecord> = resources.toPersistentMap()
