package com.typewritermc.realm.testing

import com.typewritermc.authoring.SubmissionKey
import com.typewritermc.authoring.edit.AuthoringPlanRejected
import com.typewritermc.authoring.edit.requiredExpectations
import com.typewritermc.authoring.edit.valueAt
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringPublicationQuery
import com.typewritermc.protocol.transport.generated.authoringStateQuery
import com.typewritermc.realm.edit.WorkingViewEditContext
import com.typewritermc.services.libs.communicator.contract.UnaryContract
import com.typewritermc.testkit.setup.EditRefused
import com.typewritermc.testkit.setup.SetupEdit
import com.typewritermc.testkit.setup.SetupEditor
import skirout.editor.v1.authoring.AdmissionWindow
import skirout.editor.v1.authoring.AuthoringScope
import skirout.editor.v1.authoring.AuthoringState
import skirout.editor.v1.authoring.CommitPreparedEditRequest
import skirout.editor.v1.authoring.CommitPreparedEditResponse
import skirout.editor.v1.authoring.EditIntent
import skirout.editor.v1.authoring.FieldEditBasis
import skirout.editor.v1.authoring.PreparedEdit
import skirout.editor.v1.authoring.QueryAuthoringStateRequest
import skirout.editor.v1.authoring.QueryAuthoringStateResponse
import skirout.editor.v1.publication.PublicationView
import skirout.editor.v1.publication.PublicationViewId
import skirout.editor.v1.publication.QueryPublicationViewRequest
import skirout.editor.v1.publication.QueryPublicationViewResponse
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ValueLocation

/** Calls the routes of a running Realm as an organization member does. */
interface RealmWire {
    /** Sends [request] to the route of [contract] and returns its reply; fails when the request gets none. */
    suspend fun <Request : Any, Response : Any> call(
        contract: RealmRouteScope.() -> UnaryContract<RealmRouteScope, Request, Response>,
        request: Request,
    ): Response

    /** Sends [request] to the commit route, whose subject names the calling member. */
    suspend fun commit(request: CommitPreparedEditRequest): CommitPreparedEditResponse
}

/**
 * The Realm's current publication review, or null while it moves: a query names the view it expects, the Realm answers
 * another with its id, and a review that changed on each of [VIEW_QUERIES] queries is still moving.
 */
suspend fun RealmWire.publicationView(): PublicationView? {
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

/** How often a view query follows the review while it keeps changing. */
private const val VIEW_QUERIES = 3

/**
 * Edits a running Realm the way the in process editor edits a fixture: each edit runs the Realm's own planner over a
 * view store of the authored state the Realm reports over [wire], with the catalog of [artifacts] activated as the
 * Realm's installed generation, and the prepared edit goes back through the commit route. [artifacts] are those the
 * running Realm loads, so the planner knows exactly the types the Realm checks an edit against.
 */
class RemoteSetupEditor(
    private val wire: RealmWire,
    artifacts: List<GeneratedProviderArtifact>,
) : SetupEditor,
    AutoCloseable {
    private val catalog = RealmCatalog(realm = artifacts)
    private var active: ActiveCatalog? = null

    /** The window of the state the last edit was planned on, which its commit carries. */
    private var window: AdmissionWindow? = null

    override suspend fun <T> edit(
        name: String,
        block: suspend SetupEdit.() -> T,
    ): T {
        val state = currentState()
        window = state.window
        val resources = state.resources.associate { it.id to it.content }
        return viewStore(activated(state.generation).lease.retain(), resources).use { store ->
            store.capture().use { lease ->
                try {
                    WorkingViewSetupEdit(WorkingViewEditContext(lease.root, name), lease.root).block()
                } catch (rejected: AuthoringPlanRejected) {
                    throw EditRefused(rejected.problems)
                }
            }
        }
    }

    override suspend fun commit(
        edit: PreparedEdit,
        submission: SubmissionKey,
    ): CommitPreparedEditResponse =
        wire.commit(
            CommitPreparedEditRequest(
                edit = edit,
                submission = submissionOf(submission, checkNotNull(window) { "A commit needs an edit planned on a state." }),
            ),
        )

    /** The value the Realm holds at [at] now. */
    suspend fun saved(at: ValueLocation): DataValue? =
        currentState()
            .resources
            .firstOrNull { it.id == at.resource }
            ?.content
            ?.valueAt(at.path)

    /** Every saved fact an edit of the value at [at] relies on now, as the panel keeps it when its user clicks. */
    suspend fun basisOf(at: ValueLocation): FieldEditBasis {
        val state = currentState()
        val resources = state.resources.associate { it.id to it.content }
        val write = EditIntent.createSetValue(at = at, value = DataValue.NULL)
        val edit = PreparedEdit(catalog = state.generation, expectations = emptyList(), intents = listOf(write))
        return viewStore(activated(state.generation).lease.retain(), resources).use { store ->
            store.capture().use { lease ->
                FieldEditBasis(
                    catalog = state.generation,
                    window = state.window,
                    expectations = lease.root.facts.requiredExpectations(edit),
                )
            }
        }
    }

    override fun close() {
        active?.close()
        active = null
    }

    /**
     * The Realm's saved authoring state under its installed catalog. A query names the generation it expects, and the
     * Realm answers a query for another one with its own, so the first query asks for none.
     */
    private suspend fun currentState(): AuthoringState {
        var generation = CatalogGeneration(value = "")
        repeat(STATE_QUERIES) {
            val request = QueryAuthoringStateRequest(generation = generation, scope = AuthoringScope.WHOLE)
            when (val queried = wire.call(RealmRouteScope::authoringStateQuery, request)) {
                is QueryAuthoringStateResponse.StateWrapper -> return queried.value
                is QueryAuthoringStateResponse.CatalogChangedErrorWrapper -> generation = queried.value.actualGeneration
                else -> error("the Realm answered its authoring state query with $queried")
            }
        }
        error("the Realm changed its catalog on each of $STATE_QUERIES authoring state queries")
    }

    /** The local catalog activated as [generation], kept while the Realm stays on it. */
    private fun activated(generation: CatalogGeneration): ActiveCatalog =
        active?.takeIf { it.lease.generation == generation }
            ?: catalog.activate(generation.value).also {
                close()
                active = it
            }
}

/** How often an edit asks for the authoring state while the Realm keeps changing its catalog. */
private const val STATE_QUERIES = 3

private fun ActiveCatalog.close() {
    owner?.close()
    lease.close()
}
