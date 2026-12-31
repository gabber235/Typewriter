package com.typewritermc.realm.routes

import com.typewritermc.authoring.InitializationRuntime
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.checking.RealmCheckRuntime
import com.typewritermc.realm.edit.AuthoringRepository
import com.typewritermc.realm.edit.FieldEditAuthority
import com.typewritermc.realm.operation.ResourceOperationRuntime
import com.typewritermc.realm.publication.CompiledRootStatuses
import com.typewritermc.realm.publication.PublicationResults
import com.typewritermc.realm.publication.RealmPublicationCoordinator
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.router.CommunicatorRoutes
import com.typewritermc.services.libs.communicator.router.communicatorRoutes

/**
 * Rebinds long lived Realm services to one messaging session without transferring service lifecycle ownership.
 *
 * The route factory is a composition root: each dependency backs one family of routes it registers.
 */
@Suppress("LongParameterList")
internal class RealmRouteFactory(
    private val stored: (RealmRouteScope, Communicator) -> StoredRoutes,
    private val authoring: AuthoringRepository,
    private val fieldEdits: (Communicator) -> FieldEditAuthority,
    private val views: AuthoringViewStore,
    private val checks: RealmCheckRuntime,
    private val compiledContent: PublicationResults,
    private val compiledRootStatuses: CompiledRootStatuses,
    private val publisher: RealmPublicationCoordinator,
    private val editorCatalog: RealmEditorCatalogSource,
    private val preparation: InitializationRuntime,
    private val presentationSearch: RealmPresentationSearchSource,
    private val capabilityInvocations: RealmCapabilityInvocationSource,
    private val editorUpdates: EditorUpdatePublisher,
) {
    private var activeStore: StoredRoutes? = null

    suspend fun disconnect() {
        activeStore?.close()
        activeStore = null
    }

    fun create(
        address: RealmRouteScope,
        communicator: Communicator,
    ): CommunicatorRoutes {
        check(activeStore == null)
        val storedRoutes = stored(address, communicator)
        activeStore = storedRoutes
        editorUpdates.configure(address, communicator)
        val authoringRoutes = AuthoringRoutes(authoring, views, checks::findings, fieldEdits(communicator), address = address)
        val collectionReadRoutes = CollectionReadRoutes(views, address)
        val formulaRoutes = FormulaRoutes(views, address)
        val contentTypeRoutes = ContentTypeRoutes(views, address)
        val compiledContentRoutes = EditorCompiledContentRoutes(compiledContent, address)
        val compiledResourceStatusRoutes = EditorCompiledResourceStatusRoutes(views, compiledRootStatuses, address)
        val publicationRoutes = PublicationRoutes(publisher, address)
        val editorCatalogRoutes = EditorCatalogRoutes(editorCatalog, preparation, address)
        val presentationSearchRoutes = RealmPresentationSearchRoutes(presentationSearch, address)
        val capabilityInvocationRoutes = RealmCapabilityInvocationRoutes(capabilityInvocations, address)
        val resourceOperationRoutes =
            ResourceOperationRoutes(
                ResourceOperationRuntime(views),
                address,
            )
        return communicatorRoutes {
            storedRoutes.register(this)
            authoringRoutes.register(this)
            collectionReadRoutes.register(this)
            formulaRoutes.register(this)
            contentTypeRoutes.register(this)
            compiledContentRoutes.register(this)
            compiledResourceStatusRoutes.register(this)
            publicationRoutes.register(this)
            editorCatalogRoutes.register(this)
            presentationSearchRoutes.register(this)
            capabilityInvocationRoutes.register(this)
            resourceOperationRoutes.register(this)
        }
    }
}
