package com.typewritermc.engine.values

import com.typewritermc.authoring.Availability
import com.typewritermc.discovery.LiteralNames
import com.typewritermc.engine.events.EngineContent
import com.typewritermc.engine.live.LiveProducers
import com.typewritermc.engine.live.LiveValue
import com.typewritermc.engine.observation.LiveAll
import com.typewritermc.engine.observation.LiveQuery
import com.typewritermc.engine.observation.RemoteState
import com.typewritermc.engine.overrides.OverrideAt
import com.typewritermc.engine.overrides.OverridesHere
import com.typewritermc.engine.session.FollowedRows
import com.typewritermc.engine.session.SessionClaim
import com.typewritermc.engine.stored.StoredView
import com.typewritermc.engine.stored.covers
import com.typewritermc.engine.stored.found
import com.typewritermc.engine.stored.reaches
import com.typewritermc.formula.FormulaFunction
import com.typewritermc.formula.books.BookCopies
import com.typewritermc.formula.chain.FormulaPlace
import com.typewritermc.formula.chain.PublishedOutputs
import com.typewritermc.formula.chain.identity
import com.typewritermc.formula.check.CatalogType
import com.typewritermc.formula.check.ExtensionName
import com.typewritermc.formula.check.FormulaOutput
import com.typewritermc.formula.execution.EngineOverrides
import com.typewritermc.formula.graph.InputKey
import com.typewritermc.formula.graph.Query
import com.typewritermc.formula.graph.QueryReads
import com.typewritermc.formula.graph.UntrackedEnvironment
import com.typewritermc.formula.values.RecordValues
import com.typewritermc.formula.values.ValueReads
import com.typewritermc.formula.values.ValueSource
import com.typewritermc.formula.values.storedAt
import com.typewritermc.formula.values.valuePrefix
import com.typewritermc.identity.Engine
import com.typewritermc.identity.Identity
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.identity.Session
import com.typewritermc.live.Live
import com.typewritermc.live.LiveAnswer
import com.typewritermc.live.LiveKey
import com.typewritermc.services.libs.communicator.kv.LeasePrevious
import com.typewritermc.types.NativeBindingRegistry
import com.typewritermc.types.catalog.CheckedCatalog
import com.typewritermc.types.catalog.CheckedType
import com.typewritermc.types.catalog.completeTypeOf
import skirout.editor.v1.compiled_content.CompiledExport
import skirout.editor.v1.stored.StoredPlace
import skirout.editor.v1.type_catalog.AuthoringRecord
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.TypeDefinition
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.kernel.v1.resource_id.ResourceId
import java.time.Instant

/**
 * What the engine graph reads: the content this engine applied and the sessions bucket as this engine sees it, the
 * sessions it [claims] and the [followed] sessions of each protagonist whose follow caught up. As a [ValueSource] it
 * gives the shared value queries the applied publication's records, so an entry value is read, and a formula evaluated,
 * by the same queries the realm runs.
 */
data class EngineState(
    val engine: Engine,
    val content: EngineContent,
    val claims: Map<Session, SessionClaim>,
    val followed: Map<Protagonist, FollowedRows> = emptyMap(),
    val stored: StoredView = StoredView(emptyMap(), emptyMap(), 0, false),
    val storedQueries: Set<StoredPlace> = emptySet(),
    val providerVersions: Map<String, Long> = emptyMap(),
    val live: Map<LiveKey<*>, LiveAnswer<*>> = emptyMap(),
    val producers: LiveProducers = LiveProducers.NONE,
    internal val remote: RemoteState? = null,
    /** The engine's clock in whole seconds, as of the last advance. */
    val time: kotlin.time.Instant = kotlin.time.Instant.DISTANT_PAST,
    internal val arrivals: Arrivals = Arrivals(engine).after(emptyMap(), claims, 0),
    /** One memory for all states of an engine, which orders what they say by their [moment]. */
    internal val stays: Stays = Stays(),
    internal val moment: Long = 0,
    internal val goingOn: Set<OverrideAt> = emptySet(),
    /** How many publications this engine applied, the one that runs now included. */
    internal val publications: Long = 0,
) : ValueSource {
    /** The sessions this engine holds: those it claims. */
    val held: Set<Session> get() = claims.keys

    override val records: Map<ResourceId, AuthoringRecord> get() = content.values?.records.orEmpty()

    /** Everything that runs, each copy of it that a use of a reusable book makes under its own path. */
    internal val identities: Set<ResourceIdentity<*>>
        get() =
            content.values
                ?.copies
                ?.keys
                ?.mapTo(linkedSetOf()) { it.identity }
                .orEmpty()

    override fun values(reads: QueryReads<ValueSource>): ValueReads = EngineValueReads(reads)
}

/** A missing follow is pending. A loaded empty result is authoritative absence. */
internal data class StoredRows(
    val query: StoredPlace,
) : InputKey<EngineState, Map<StoredPlace, DataValue>> {
    internal fun answer(environment: EngineState): Map<StoredPlace, DataValue>? =
        if (environment.stored.ready && environment.storedQueries.any { covers(it, query) } &&
            environment.stored.pending.none { reaches(query, it) }
        ) {
            environment.stored.values.found(query)
        } else {
            null
        }

    override fun read(environment: EngineState): Map<StoredPlace, DataValue> =
        answer(environment) ?: throw NotLoaded("Stored rows at $query")
}

/**
 * The time in whole seconds, for an answer the graph keeps, such as whether a book applies. Reading it is what makes the
 * engine bring it up to date once a second, so an answer that does not depend on the clock costs nothing as time passes.
 */
internal data object EngineTime : InputKey<EngineState, kotlin.time.Instant> {
    override fun read(environment: EngineState): kotlin.time.Instant = environment.time
}

/** The applied content, which changes with each publication. */
internal data object AppliedContent : InputKey<EngineState, EngineContent> {
    override fun read(environment: EngineState): EngineContent = environment.content
}

/** How many publications were applied, so the same content applied again is another one. */
internal data object PublicationCount : InputKey<EngineState, Long> {
    override fun read(environment: EngineState): Long = environment.publications
}

/** That publication [number] was applied. Its value never changes: a read of it is what opens it, as [NewestPublication] says. */
internal data class PublicationApplied(
    val number: Long,
) : InputKey<EngineState, Unit> {
    override fun read(environment: EngineState) = Unit
}

/**
 * Demands the newest publication as an input of its own. Whoever hears what opens and closes in the graph so hears of each
 * publication there too, in one order with the keys that come and go.
 */
internal data object NewestPublication : Query<EngineState, Unit> {
    context(reads: QueryReads<EngineState>)
    override fun compute() = reads.read(PublicationApplied(reads.read(PublicationCount)))
}

/** The subjects this engine holds: each session it claims and each protagonist of one. */
internal data object HeldSubjects : InputKey<EngineState, Set<Identity>> {
    override fun read(environment: EngineState): Set<Identity> = environment.arrivals.held
}

/** The id of this engine's current claim on each session it holds, which changes when it claims a session again. */
internal data object HeldClaims : InputKey<EngineState, Map<Session, String>> {
    override fun read(environment: EngineState): Map<Session, String> = environment.claims.mapValues { it.value.id }
}

/** This engine's claim on a session, when its connection began, and since when the session runs, null until a write told. */
internal data class Connection(
    val claim: String,
    val connected: Instant,
    val since: Instant?,
)

/** This engine's connections. A session taken over from another engine or a vacancy runs since before this one began. */
internal data object ConnectedSince : InputKey<EngineState, Map<Session, Connection>> {
    override fun read(environment: EngineState): Map<Session, Connection> =
        environment.claims.mapValues { (_, claim) ->
            val since =
                when (val found = claim.landed) {
                    is LeasePrevious.Kept -> found.value.since
                    LeasePrevious.None, LeasePrevious.Expired -> claim.claimed
                    null -> null
                }
            Connection(claim.id, claim.claimed, since)
        }
}

/** When this run of the engine started. */
internal data object RunStarted : InputKey<EngineState, Instant> {
    override fun read(environment: EngineState): Instant = environment.remote?.started ?: Instant.EPOCH
}

/**
 * The live sessions of [protagonist] in the sessions bucket, held or vacant, by session id: the reader half. Until its
 * follow caught up it has no answer ([NotLoaded]), never an empty one; reading it is what makes the engine follow it.
 */
internal data class FollowedSessions(
    val protagonist: Protagonist,
) : InputKey<EngineState, FollowedRows> {
    override fun read(environment: EngineState): FollowedRows =
        environment.followed[protagonist] ?: throw NotLoaded("The sessions of ${protagonist.principal}")
}

internal data class PublishedOwner(
    val resource: ResourceId,
) : InputKey<EngineState, ResourceId?> {
    override fun read(environment: EngineState): ResourceId? = environment.content.values?.owners[resource]
}

/** The whole stored record of [resource] in the applied publication, or null when it holds none. */
internal data class PublishedRecord(
    val resource: ResourceId,
) : InputKey<EngineState, AuthoringRecord?> {
    override fun read(environment: EngineState): AuthoringRecord? = environment.records[resource]
}

/**
 * What a formula naming [resource] reads, as the applied publication compiled its exports, or null when naming it gives a
 * reference.
 */
internal data class PublishedExport(
    val resource: ResourceId,
) : InputKey<EngineState, CompiledExport?> {
    override fun read(environment: EngineState): CompiledExport? = environment.content.values?.exports[resource]
}

/** The copies that uses of reusable books make in the applied publication, worked out anew for each one. */
internal data object PublishedCopies : InputKey<EngineState, BookCopies?> {
    override fun read(environment: EngineState): BookCopies? = environment.content.values?.copies
}

/** What chains carry through the applied publication, worked out anew for each one. */
internal data object ChainsPublished : InputKey<EngineState, PublishedOutputs?> {
    override fun read(environment: EngineState): PublishedOutputs? = environment.content.values?.outputs
}

/**
 * What a formula at [place] of [entry] can read of the entries a chain passes. Its answer cuts off, so a publication that changes nothing
 * here checks no formula of the entry again.
 */
private data class OutputsAt(
    val entry: ResourceId,
    val place: FormulaPlace,
) : Query<EngineState, List<FormulaOutput>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): List<FormulaOutput> = reads.read(ChainsPublished)?.readable(entry, place).orEmpty()
}

/** The name of every output [entry] declares, which cuts off as [OutputsAt] does. */
private data class OutputNamesOf(
    val entry: ResourceId,
) : Query<EngineState, Set<String>> {
    context(reads: QueryReads<EngineState>)
    override fun compute(): Set<String> = reads.read(ChainsPublished)?.names(entry).orEmpty()
}

/** The content types the applied publication declares: the catalog every value is read in changes only with them. */
internal data object ContentTypes : InputKey<EngineState, List<TypeDefinition>> {
    override fun read(environment: EngineState): List<TypeDefinition> =
        environment.content.values
            ?.contentTypes
            .orEmpty()
}

/**
 * The engine's answers to the shared value queries, built per query run: records through [PublishedRecord], values
 * through the rows of [RecordValues] under their location, exports through [PublishedExport], and the catalog through
 * [ContentTypes], so each answer is a tracked read of the applied publication. Every name a published formula holds is
 * stored as a reference, so a name that has none names nothing.
 */
private class EngineValueReads(
    private val reads: QueryReads<ValueSource>,
) : ValueReads {
    @OptIn(UntrackedEnvironment::class)
    private val published: PublishedValues
        get() = (reads.environment as EngineState).content.values ?: throw NotLoaded("The applied publication")

    override val catalog: CheckedCatalog
        get() {
            reads.read(ContentTypes)
            return published.catalog
        }

    override val bindings: NativeBindingRegistry
        get() {
            reads.read(ContentTypes)
            return published.bindings
        }

    override val functions: Map<String, List<FormulaFunction>> get() = published.formulas.functions

    override val typeNames: Map<String, List<CatalogType>> get() = published.formulas.typeNames

    override val typeExtensions: Set<ExtensionName> get() = published.formulas.typeExtensions

    override val literals: LiteralNames get() = published.formulas.literals

    override val copies: BookCopies? get() = reads.read(PublishedCopies)

    override fun owner(resource: ResourceId): ResourceId? = reads.read(PublishedOwner(resource))

    override fun record(resource: ResourceId): AuthoringRecord? = reads.read(PublishedRecord(resource))

    override val hasStoredValues: Boolean get() = true

    override val hasLiveValues: Boolean get() = true

    override val overrides: EngineOverrides = OverridesHere(reads)

    override fun <T : Live> live(key: LiveKey<T>): LiveAnswer<T> = reads.read(LiveValue(key))

    override fun <T : Live> liveAll(declaration: String): List<T> = reads.read(LiveAll(LiveQuery<T>(declaration))).map { it.value }

    override fun storedRow(query: StoredPlace): DataValue? = storedRows(query)[query]

    override fun storedRows(query: StoredPlace): Map<StoredPlace, DataValue> = reads.read(StoredRows(query))

    override fun value(at: ValueLocation): Availability<DataValue> {
        reads.follow(RecordValues, at.valuePrefix)
        val stored =
            published.records[at.resource]
                ?.storedAt(at.resource, at.path, catalog)
                ?.second
        return if (stored == null || stored == DataValue.UNFILLED) Availability.Unavailable(listOf(at)) else Availability.Available(stored)
    }

    override fun resourceType(resource: ResourceId): CheckedType? =
        record(resource)?.let { catalog.completeTypeOf(resource, it.configuration) }

    override fun names(
        at: ValueLocation,
        name: String,
    ): List<ResourceId> = emptyList()

    override fun outputs(
        entry: ResourceId,
        place: FormulaPlace,
    ): List<FormulaOutput> = reads.read(OutputsAt(entry, place))

    override fun outputNames(entry: ResourceId): Set<String> = reads.read(OutputNamesOf(entry))

    override fun exportOf(resource: ResourceId): CompiledExport? = reads.read(PublishedExport(resource))
}

/** A provider availability signal. A source keeps this observed even while the provider reports absence. */
internal data class ProviderVersion(
    val id: String,
) : InputKey<EngineState, Long> {
    override fun read(environment: EngineState): Long = environment.providerVersions[id] ?: 0
}
