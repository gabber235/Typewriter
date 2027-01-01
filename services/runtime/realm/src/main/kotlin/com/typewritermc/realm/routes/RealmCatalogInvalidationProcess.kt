package com.typewritermc.realm.routes

import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.editorCatalogWatch
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.storage.Retries
import com.typewritermc.services.libs.communicator.client.Communicator
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.launch
import skirout.editor.v1.catalog.CatalogInvalidated
import skirout.editor.v1.type_catalog.CatalogGeneration

/**
 * Publishes discovery generation invalidations independently of client request lifetimes. Replacing the
 * communicator cancels and joins the old publisher before subscribing on the new connection. Failed publications
 * retry under the injected retry policy until successful. Each communicator receives the installed generation before routes are exposed. A newer
 * generation cancels the older retry loop.
 */
class RealmCatalogInvalidationProcess internal constructor(
    private val catalogs: RealmCatalogStore,
    private val scope: CoroutineScope,
    private val retries: Retries,
) {
    private var publisher: Job? = null

    /**
     * Binds catalog invalidation delivery to a new Realm communicator and waits for its subscriber to be installed.
     *
     * The installed generation is announced for every communicator. Failed publication retries until the generation
     * is delivered or a newer generation supersedes it.
     */
    internal suspend fun replaceCommunicator(
        communicator: Communicator,
        address: RealmRouteScope,
    ) {
        stop()
        val contract = address.editorCatalogWatch
        val announced = CompletableDeferred<Unit>()
        val replacement =
            scope.launch(start = CoroutineStart.UNDISPATCHED) {
                catalogs.changes
                    .onStart { emit(catalogs.captureCurrent().use { it.generation }) }
                    .map { it.value }
                    .distinctUntilChanged()
                    .collectLatest { generation ->
                        retries.until("realm.editor.catalog.invalidate", "realm-editor-catalog-invalidation-failed") {
                            communicator
                                .publishUpdate(
                                    contract = contract,
                                    address = address,
                                    update = CatalogInvalidated(generation = CatalogGeneration(value = generation)),
                                ).requirePublished()
                        }
                        announced.complete(Unit)
                    }
            }
        replacement.invokeOnCompletion { failure ->
            if (failure != null) announced.completeExceptionally(failure)
        }
        publisher = replacement
        announced.await()
    }

    /** Cancels and joins the current invalidation publisher before its communicator is discarded. */
    internal suspend fun stop() {
        publisher?.cancelAndJoin()
        publisher = null
    }
}
