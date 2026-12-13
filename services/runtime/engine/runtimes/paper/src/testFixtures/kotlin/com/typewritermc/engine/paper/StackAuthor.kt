package com.typewritermc.engine.paper

import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringPublicationQuery
import com.typewritermc.protocol.transport.generated.authoringPublish
import com.typewritermc.realm.testing.RealmWire
import com.typewritermc.realm.testing.RemoteSetupEditor
import com.typewritermc.services.libs.communicator.contract.UnaryContract
import com.typewritermc.services.libs.communicator.result.CommunicationResult
import com.typewritermc.setup.Setup
import com.typewritermc.testkit.setup.SetupApplier
import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import skirout.editor.v1.publication.PublicationStatus
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.publication.PublicationViewId
import skirout.editor.v1.publication.PublishAuthoringRequest
import skirout.editor.v1.publication.QueryPublicationViewRequest
import skirout.editor.v1.publication.QueryPublicationViewResponse
import skirout.editor.v1.type_catalog.PublicationId
import java.nio.file.Path
import kotlin.io.path.exists
import kotlin.io.path.readLines
import kotlin.time.Duration
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.minutes
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * Writes content into the stack's Realm and publishes it, as the stack owner does from the panel, with the author
 * credentials `cargo xtask e2e game` hands the test JVM: `STACK_AUTHOR_CREDS`, `STACK_AUTHOR_INBOX` (the prefix its
 * replies arrive below), `STACK_ORGANIZATION` and `STACK_REALM`. Setups are planned in this JVM by the Realm's own
 * planner over the state the Realm reports, with the artifacts the Realm loads (see [stackRealmArtifacts]).
 */
internal class StackAuthor private constructor(
    private val stack: StackConnection,
    private val scope: RealmRouteScope,
    artifacts: List<GeneratedProviderArtifact>,
) : RealmWire {
    private val editor = RemoteSetupEditor(this, artifacts)

    /** Edits run one at a time: the editor keeps one activated catalog, which a change of generation replaces. */
    private val editing = Mutex()

    /** Where the game bridge appends each publication the game Paper's engine applied, one id per line. */
    private val appliedPublications: Path = Path.of(stackValue("STACK_GAME_ENGINE"), "applied-publications")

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
     * Paper's engine applied the selected publication, which the game bridge reports in [appliedPublications]. An empty
     * review selects no publication, so there is nothing for the engine to apply.
     */
    private suspend fun published(edit: suspend () -> Unit) {
        editing.withLock { edit() }
        val started = TimeSource.Monotonic.markNow()
        val selected = selected(started) ?: return
        while (started.elapsedNow() < PUBLISH_LIMIT) {
            if (applied(selected)) return
            delay(POLL)
        }
        error("after $PUBLISH_LIMIT the game Paper's engine has not applied publication ${selected.value}")
    }

    /** Whether the game Paper's engine applied [publication]; the bridge only ever appends, so a later one hides none. */
    private fun applied(publication: PublicationId): Boolean =
        appliedPublications.exists() && publication.value in appliedPublications.readLines()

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

    companion object {
        private val opening = Mutex()

        @Volatile
        private var shared: StackAuthor? = null

        /** The test JVM's one author, connected on first use and kept until the JVM ends. */
        suspend fun shared(): StackAuthor = shared ?: opening.withLock { shared ?: fromEnvironment().also { shared = it } }

        /** Connects to the stack the environment names. */
        private suspend fun fromEnvironment(): StackAuthor =
            StackAuthor(
                StackConnection.open("author", "STACK_AUTHOR_CREDS", "STACK_AUTHOR_INBOX"),
                RealmRouteScope(organizationId = stackValue("STACK_ORGANIZATION"), realmId = stackValue("STACK_REALM")),
                stackRealmArtifacts(),
            )

        /** How long publishing and the engine applying it may take before it fails, the Realm checking and compiling meanwhile. */
        private val PUBLISH_LIMIT: Duration = 2.minutes

        /** How long publishing waits before it reads the review again. */
        private val POLL: Duration = 250.milliseconds

        /** How often a view query follows the review while it keeps changing. */
        private const val VIEW_QUERIES = 3
    }
}
