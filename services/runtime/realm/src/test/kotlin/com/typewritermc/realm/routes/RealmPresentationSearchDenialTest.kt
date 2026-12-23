package com.typewritermc.realm.routes

import com.typewritermc.capability.RealmCapabilityPermissionDeniedException
import com.typewritermc.capability.realmSearch
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.EditorPresentationSearchAddress
import com.typewritermc.protocol.transport.generated.editorPresentationSearch
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import skirout.editor.v1.search.RealmPresentationSearchUpdate
import skirout.editor.v1.type_catalog.DataValue
import kotlin.io.path.createTempDirectory
import kotlin.time.Duration.Companion.seconds

/** How a search ends for the panel when its provider denies permission, over the routes a panel uses. */
val RealmPresentationSearchDenialTest by testSuite {
    test("a provider that denies permission after it found rows ends the search as denied, with its reason") {
        val search =
            realmSearch<DataValue> {
                partial(texts("alex"))
                throw RealmCapabilityPermissionDeniedException("The rows are locked")
            }
        val artifact = createTempDirectory("search-denial")
        val searches = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        try {
            RealmCatalogStore().use { catalogs ->
                catalogs.replace(searchCatalog(artifact, FixtureSearch(search)))
                RealmFixture.core().use { realm ->
                    val source = CapabilityRealmPresentationSearchSource(searches, catalogs, realm.views)
                    RouteFixture { address, _ -> communicatorRoutes { RealmPresentationSearchRoutes(source, address).register(this) } }
                        .use { routes ->
                            val panel = RealmActorRouteScope(routes.address.organizationId, routes.address.realmId, "ada")
                            val watch = panel.editorPresentationSearch("search")
                            val address = EditorPresentationSearchAddress(panel, "search")
                            routes.callAs("ada", watch.initial, address, validSearchRequest())

                            eventually(5.seconds) { routes.updates(watch, address).size shouldBe 2 }
                            val (rows, ending) = routes.updates(watch, address).map { it.update }
                            rows.shouldBeInstanceOf<RealmPresentationSearchUpdate.SnapshotWrapper>().value.values shouldBe texts("alex")
                            val denied = ending.shouldBeInstanceOf<RealmPresentationSearchUpdate.PermissionDeniedErrorWrapper>().value
                            denied.subscriptionId shouldBe validSearchRequest().subscriptionId
                            denied.diagnostics.single().message shouldBe "The rows are locked"
                        }
                }
            }
        } finally {
            searches.cancel()
            artifact.toFile().deleteRecursively()
        }
    }
}
