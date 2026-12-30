package com.typewritermc.engine.paper

import com.typewritermc.authoring.of
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.engine.observation.publicationReports
import com.typewritermc.engine.pages.Variable
import com.typewritermc.events.Overridable
import com.typewritermc.game.GameValueFields
import com.typewritermc.identity.Engine
import com.typewritermc.identity.EngineId
import com.typewritermc.identity.PrincipalId
import com.typewritermc.identity.Protagonist
import com.typewritermc.identity.ResourceIdentity
import com.typewritermc.playtest.GamePlayer
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.RealmServiceRouteScope
import com.typewritermc.protocol.transport.generated.authoringEditCommit
import com.typewritermc.protocol.transport.generated.authoringPublicationQuery
import com.typewritermc.protocol.transport.generated.authoringPublish
import com.typewritermc.protocol.transport.generated.storedCommit
import com.typewritermc.protocol.transport.generated.storedFollow
import com.typewritermc.realm.testing.RealmCatalog
import com.typewritermc.realm.testing.RealmWire
import com.typewritermc.realm.testing.RemoteSetupEditor
import com.typewritermc.services.libs.communicator.contract.UnaryContract
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.setup.Setup
import com.typewritermc.setup.SetupHandle
import com.typewritermc.stored.ServerReport
import com.typewritermc.stored.Settable
import com.typewritermc.stored.StoredCodec
import com.typewritermc.testing.gamebridge.SelectPlaytestGate
import com.typewritermc.testkit.setup.SetupApplier
import com.typewritermc.types.toSkir
import com.typewritermc.types.unwrapNamed
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.FieldEditBasis
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.publication.PublicationViewId
import skirout.editor.v1.publication.PublishAuthoringRequest
import skirout.editor.v1.publication.QueryPublicationViewRequest
import skirout.editor.v1.publication.QueryPublicationViewResponse
import skirout.editor.v1.stored.CommitStoredResponse
import skirout.editor.v1.stored.FollowStoredRequest
import skirout.editor.v1.stored.FollowStoredResponse
import skirout.editor.v1.stored.StoredDecision
import skirout.editor.v1.stored.StoredLifetime
import skirout.editor.v1.stored.StoredSubmission
import skirout.editor.v1.stored.SubmittedCall
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.PublicationId
import skirout.editor.v1.type_catalog.TypeDefinitionId
import skirout.editor.v1.type_catalog.ValueLocation
import skirout.editor.v1.watch.ContentReport
import java.nio.file.Path
import java.util.UUID
import kotlin.io.path.exists
import kotlin.io.path.readLines
import kotlin.io.path.readText
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * Writes content into the stack's Realm and publishes it, as the stack owner does from the panel, with the author
 * credentials `cargo xtask e2e game` hands the test JVM: `STACK_AUTHOR_CREDS`, `STACK_AUTHOR_USER`, `STACK_AUTHOR_INBOX` (the prefix its
 * replies arrive below), `STACK_ORGANIZATION` and `STACK_REALM`. Setups are planned in this JVM by the Realm's own
 * planner over the state the Realm reports, with the artifacts the Realm loads (see [stackRealmArtifacts]).
 * Stored selections use the same credentials on the service reply prefix `STACK_AUTHOR_STORED_INBOX`.
 */
internal class StackAuthor private constructor(
    private val stack: StackConnection,
    private val stored: StackConnection,
    private val scope: RealmRouteScope,
    /** The service the stored requests are sent as. It runs no engine of the topology, so it writes ordinary data only. */
    private val service: RealmServiceRouteScope,
    private val user: String,
    artifacts: List<GeneratedProviderArtifact>,
) : RealmWire {
    private val editor = RemoteSetupEditor(this, artifacts)

    /** Edits run one at a time: the editor keeps one activated catalog, which a change of generation replaces. */
    private val editing = Mutex()

    /** Where the stack wrote the service the game Paper's engine reports as. */
    private val gameEngine: Path = Path.of(stackValue("STACK_GAME_ENGINE"), "active")

    private val storedEditing = Mutex()
    private val storedEpoch = UUID.randomUUID().toString()
    private val storedEngine = "game-author-$storedEpoch"
    private var nextStoredSequence = 1L
    private var pendingStored: StoredSubmission? = null
    private val storedCatalog = RealmCatalog(realm = artifacts).activate("game-bridge")
    private val storedCodec = StoredCodec(storedCatalog.lease.checked, storedCatalog.lease.nativeBindings)
    private val appliedStored: Path = Path.of(stackValue("STACK_GAME_ENGINE"), "stored-values")

    /** A new panel tab of this author. */
    fun tab(): StackTab = StackTab(stack, scope.organizationId, scope.realmId, user, storedCodec, this)

    /** The value the stack's Realm holds at [at] now, published or not. */
    suspend fun saved(at: ValueLocation): DataValue? = editing.withLock { editor.saved(at) }

    /** The one thing of the game of [type] the stack's Realm has. */
    suspend fun gameThing(type: TypeDefinitionId): GameThing {
        val id = editing.withLock { editor.edit("find") { sectionId(type) } }
        val thing = checkNotNull(id) { "The stack's Realm has no $type; is its extension loaded?" }
        val keys = saved(ValueLocation.of(thing.toSkir(), GameValueFields.keys.path))?.unwrapNamed() as DataValue.ListValueWrapper
        return GameThing(SetupHandle(thing), keys.value.items.map { it.id.value })
    }

    /** What this author sees of the value at [at] now. A server fills it only while that still holds. */
    suspend fun seen(at: ValueLocation): FieldEditBasis = editing.withLock { editor.basisOf(at) }

    /** Selects one shared book and waits for the game engine to apply its ordinary stored variable. */
    suspend fun select(
        player: GamePlayer,
        gate: ResourceIdentity<Variable<Protagonist, Boolean>>,
        selected: Boolean,
        awaitApplied: Boolean = true,
    ) = storedEditing.withLock {
        val started = TimeSource.Monotonic.markNow()
        // A timed out request remains uncertain. Recover its exact bytes before assigning another operation.
        if (pendingStored != null) recoverStored(started)
        val protagonist =
            Protagonist(
                PrincipalId(PrincipalId.MINECRAFT, player.uuid.toString()),
            )
        val owner = storedCodec.encode(protagonist)
        var lifetime: String? = null
        while (lifetime == null && started.elapsedNow() < PUBLISH_LIMIT) {
            when (
                val reply =
                    stored.communicator.request(
                        service.storedFollow,
                        service,
                        FollowStoredRequest(engine = storedEngine, epoch = storedEpoch, demand = emptyList(), owners = listOf(owner)),
                    )
            ) {
                is CommunicationResult.Success -> {
                    lifetime =
                        (reply.value as? FollowStoredResponse.SnapshotWrapper)
                            ?.value
                            ?.lifetimes
                            ?.singleOrNull { it.owner == owner }
                            ?.token
                }

                is CommunicationResult.Failure -> {
                    Unit
                }
            }
            if (lifetime == null) delay(POLL)
        }
        val token = checkNotNull(lifetime) { "No authoritative stored lifetime for ${player.uuid} after $PUBLISH_LIMIT" }
        val submission =
            StoredSubmission(
                engine = storedEngine,
                epoch = storedEpoch,
                sequence = nextStoredSequence,
                lifetimes = listOf(StoredLifetime(owner = owner, token = token)),
                call = SubmittedCall.SentWrapper(storedCodec.encode(SelectPlaytestGate(protagonist, gate, selected))),
                run = "$storedEpoch:$nextStoredSequence",
                seen = 0,
            )
        pendingStored = submission
        recoverStored(started)
        if (awaitApplied) {
            val key = "${player.uuid}\t${gate.resource.value}\t$token\t"
            while (started.elapsedNow() < PUBLISH_LIMIT) {
                val last = if (appliedStored.exists()) appliedStored.readLines().lastOrNull { it.startsWith(key) } else null
                if (last == "$key$selected") return@withLock
                delay(POLL)
            }
            error("The game engine did not apply book selection ${gate.resource.value} for ${player.uuid} within $PUBLISH_LIMIT")
        }
    }

    private suspend fun recoverStored(started: TimeMark) {
        val submission = checkNotNull(pendingStored)
        while (started.elapsedNow() < PUBLISH_LIMIT) {
            when (val reply = stored.communicator.request(service.storedCommit, service, submission)) {
                is CommunicationResult.Success -> {
                    val decision = (reply.value as? CommitStoredResponse.DecidedWrapper)?.value
                    if (decision != null) {
                        nextStoredSequence++
                        pendingStored = null
                        check(decision == StoredDecision.COMMITTED) { "The Realm refused a game book selection: $decision" }
                        return
                    }
                }

                is CommunicationResult.Failure -> {
                    Unit
                }
            }
            delay(POLL)
        }
        error("The Realm did not recover game book selection $storedEngine/${submission.sequence} within $PUBLISH_LIMIT")
    }

    /**
     * What the game Paper says of itself in [report], as the stack's Realm stores it, once it does. The query leaves the
     * engine open, since only one engine of the stack runs on a Paper. The output says how large the report is.
     */
    @Suppress("UNCHECKED_CAST")
    suspend fun <R : ServerReport> reported(report: (Engine) -> Settable<R>): R =
        storedEditing.withLock {
            val place = storedCodec.wire(report(Engine(EngineId("any"))).place).copy(keys = emptyList())
            val request = FollowStoredRequest(engine = storedEngine, epoch = storedEpoch, demand = listOf(place), owners = emptyList())
            val started = TimeSource.Monotonic.markNow()
            while (started.elapsedNow() < PUBLISH_LIMIT) {
                val reply = stored.communicator.request(service.storedFollow, service, request) as? CommunicationResult.Success
                val rows = (reply?.value as? FollowStoredResponse.SnapshotWrapper)?.value?.changes.orEmpty()
                val value = rows.mapNotNull { it.value }.singleOrNull()
                if (value != null) {
                    val found = storedCodec.record(value) as R
                    val bytes = DataValue.serializer.toBytes(value).size
                    println("${found::class.simpleName}: $bytes bytes, stored after ${started.elapsedNow()}")
                    return@withLock found
                }
                delay(POLL)
            }
            error("The Realm holds no report at ${place.declaration} after $PUBLISH_LIMIT")
        }

    /** Saves [setup] in the stack's Realm as one author edit, and returns once the game Paper's engine applied it. */
    suspend fun write(setup: Setup<*>) = published { SetupApplier(editor).apply(setup) }

    /** Changes what [from] created into [to] as one author edit, and returns once the game Paper's engine applied it. */
    suspend fun change(
        from: Setup<*>,
        to: Setup<*>,
    ) = published { SetupApplier(editor).change(from, to) }

    /** Deletes what [setup] created as one author edit, and returns once the game Paper's engine applied the removal. */
    suspend fun remove(setup: Setup<*>) = published { SetupApplier(editor).remove(setup) }

    /**
     * Runs [edit], then publishes until the Realm's selected publication carries every saved change: the review, read
     * after the edit committed, is current or empty. A review read right after a save cannot be one judged before it:
     * `RealmPublicationCoordinator` serves it as checking until it judged that save. Several authors share the Realm's
     * one publication gate, so another author's publication may carry this edit first, and an edit that changes no
     * runtime content leaves the selected publication as it was: the Realm's review decides, never this author's
     * publish reply.
     *
     * This is where content counts as live for the game requirements: once the review is current, it waits until the game
     * Paper's engine reports that it runs the selected publication. When another author publishes meanwhile, that later
     * publication carries this edit too, so each turn waits for the one selected by then. An empty review selects no
     * publication, so there is nothing for the engine to apply.
     */
    private suspend fun published(edit: suspend () -> Unit) {
        editing.withLock { edit() }
        val started = TimeSource.Monotonic.markNow()
        var reports: List<ContentReport>? = null
        while (started.elapsedNow() < PUBLISH_LIMIT) {
            val selected = selected(started) ?: return
            reports = publicationReports(stored.buckets, scope.realmId, gameEngine.readText())
            if (ContentReport.ActiveWrapper(selected) in reports.orEmpty()) return
            delay(POLL)
        }
        error("after $PUBLISH_LIMIT the game Paper's engine does not run the selected publication; it reports $reports")
    }

    /** Publishes until the Realm's review settles, and returns the publication it selected, or null when it selects none. */
    private suspend fun selected(started: TimeMark): PublicationId? {
        var last: PublicationView? = null
        while (started.elapsedNow() < PUBLISH_LIMIT) {
            // While the Realm checks, compiles or releases, the review is not settled, so the author reads it again
            // after POLL. A blocked or unavailable review fails at once, so waiting hides no failure.
            val view = view()
            if (view == null) {
                delay(POLL)
                continue
            }
            last = view
            when (val status = view.status) {
                is PublicationStatus.CurrentWrapper -> {
                    return status.value.selected
                }

                is PublicationStatus.EmptyWrapper -> {
                    return null
                }

                is PublicationStatus.ReadyWrapper -> {
                    call(RealmRouteScope::authoringPublish, PublishAuthoringRequest(candidate = status.value.candidate))
                }

                is PublicationStatus.BlockedWrapper -> {
                    error("the Realm blocks the publication: ${status.value.blockers}")
                }

                is PublicationStatus.UnavailableWrapper -> {
                    error("the Realm cannot publish: ${status.value.failure}")
                }

                else -> {
                    delay(POLL)
                }
            }
        }
        error("after $PUBLISH_LIMIT the selected publication does not carry the edit; the review reads ${last?.status}")
    }

    /**
     * The Realm's current publication review, or null while it moves: a query names the view it expects, the Realm answers
     * another with its id, and a review that changed on each of [VIEW_QUERIES] queries is still moving.
     */
    private suspend fun view(): PublicationView? {
        var expected = PublicationViewId(value = "")
        repeat(VIEW_QUERIES) {
            when (val queried = call(RealmRouteScope::authoringPublicationQuery, QueryPublicationViewRequest(expected = expected))) {
                is QueryPublicationViewResponse.ViewWrapper -> return queried.value
                is QueryPublicationViewResponse.ViewChangedErrorWrapper -> expected = queried.value.current
                else -> error("the Realm answered its publication view query with $queried")
            }
        }
        return null
    }

    override suspend fun <Request : Any, Response : Any> call(
        contract: RealmRouteScope.() -> UnaryContract<RealmRouteScope, Request, Response>,
        request: Request,
    ): Response =
        when (val result = stack.communicator.request(scope.contract(), scope, request)) {
            is CommunicationResult.Success -> result.value
            is CommunicationResult.Failure -> error("the author's request to the stack Realm failed: ${result.error}")
        }

    override suspend fun commit(request: CommitPreparedEditRequest): CommitPreparedEditResponse {
        val caller = RealmActorRouteScope(scope.organizationId, scope.realmId, user)
        return when (val result = stack.communicator.request(caller.authoringEditCommit, caller, request)) {
            is CommunicationResult.Success -> result.value
            is CommunicationResult.Failure -> error("the author's commit to the stack Realm failed: ${result.error}")
        }
    }

    companion object {
        private val opening = Mutex()

        @Volatile
        private var shared: StackAuthor? = null

        /** The test JVM's one author, connected on first use and kept until the JVM ends. */
        suspend fun shared(): StackAuthor = shared ?: opening.withLock { shared ?: fromEnvironment().also { shared = it } }

        /** Connects to the stack the environment names. */
        private suspend fun fromEnvironment(): StackAuthor {
            val author = StackConnection.open("author", "STACK_AUTHOR_CREDS", "STACK_AUTHOR_INBOX")
            try {
                val stored = StackConnection.open("stored author", "STACK_AUTHOR_CREDS", "STACK_AUTHOR_STORED_INBOX")
                try {
                    return StackAuthor(
                        author,
                        stored,
                        RealmRouteScope(organizationId = stackValue("STACK_ORGANIZATION"), realmId = stackValue("STACK_REALM")),
                        RealmServiceRouteScope(
                            organizationId = stackValue("STACK_ORGANIZATION"),
                            realmId = stackValue("STACK_REALM"),
                            // A service's replies arrive below its own name.
                            serviceId = stackValue("STACK_AUTHOR_STORED_INBOX").substringAfterLast('.'),
                        ),
                        stackValue("STACK_AUTHOR_USER"),
                        stackRealmArtifacts(),
                    )
                } catch (
                    @Suppress("TooGenericExceptionCaught") failure: Throwable,
                ) {
                    stored.close()
                    throw failure
                }
            } catch (
                @Suppress("TooGenericExceptionCaught") failure: Throwable,
            ) {
                author.close()
                throw failure
            }
        }

        /** How long publishing and the engine applying it may take before it fails, the Realm checking and compiling meanwhile. */
        private val PUBLISH_LIMIT: Duration = 2.minutes

        /** How long publishing waits before it reads the review again. */
        private val POLL: Duration = 250.milliseconds

        /** How often a view query follows the review while it keeps changing. */
        private const val VIEW_QUERIES = 3
    }
}

/** What the game engine has reported to the realm for this deployment. */
suspend fun <R : ServerReport> reported(report: (Engine) -> Settable<R>): R = StackAuthor.shared().reported(report)

/** Something the game has a value for: its [handle], and the ids of its [keys] in order, by which an override names them. */
class GameThing(
    val handle: SetupHandle<Overridable>,
    val keys: List<String>,
)
