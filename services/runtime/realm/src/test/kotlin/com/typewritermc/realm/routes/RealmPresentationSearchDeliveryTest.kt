package com.typewritermc.realm.routes

import com.typewritermc.capability.RealmCapabilityPermissionDeniedException
import com.typewritermc.capability.RealmSearch
import com.typewritermc.capability.realmSearch
import com.typewritermc.protocol.transport.RealmActorRouteScope
import com.typewritermc.protocol.transport.generated.EditorPresentationSearchAddress
import com.typewritermc.protocol.transport.generated.EditorPresentationSearchCancelAddress
import com.typewritermc.protocol.transport.generated.TRANSPORT_LIMITS
import com.typewritermc.protocol.transport.generated.editorPresentationSearch
import com.typewritermc.protocol.transport.generated.editorPresentationSearchCancel
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.services.libs.communicator.address.MessageAddress
import com.typewritermc.services.libs.communicator.router.communicatorRoutes
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportDelivery
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.nondeterministic.eventually
import io.kotest.matchers.ints.shouldBeLessThanOrEqual
import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import skirout.editor.v1.search.CancelRealmPresentationSearchRequest
import skirout.editor.v1.search.CancelRealmPresentationSearchResult
import skirout.editor.v1.search.RealmPresentationSearchStatus
import skirout.editor.v1.search.RealmPresentationSearchStep
import skirout.editor.v1.search.RealmPresentationSearchUpdate
import skirout.editor.v1.type_catalog.DataValue
import kotlin.io.path.createTempDirectory
import kotlin.time.Duration.Companion.seconds

/** Which address each step of a search reaches, over the routes a panel uses. */
val RealmPresentationSearchDeliveryTest by testSuite {
    test("tabs with one subscription ID receive only their own steps, numbered from one") {
        val release = CompletableDeferred<Unit>()
        served(
            realmSearch {
                partial(texts("alex"))
                release.await()
                partial(texts("bo"))
                complete()
            },
        ) {
            val first = Tab("ada", "first")
            val second = Tab("ada", "second")
            val colleague = Tab("grace", "first")
            val tabs = listOf(first, second, colleague)
            tabs.forEach { it.start() }
            eventually(5.seconds) { tabs.forEach { it.steps.size shouldBe 1 } }

            first.cancel() shouldBe CancelRealmPresentationSearchResult.CANCELED
            release.complete(Unit)

            listOf(second, colleague).forEach { tab ->
                eventually(5.seconds) { tab.steps.size shouldBe 3 }
                tab.steps.map { it.sequence } shouldBe listOf(1, 2, 3)
                tab.steps.map { it.snapshot.values } shouldBe listOf(texts("alex"), texts("bo"), emptyList<DataValue>())
                val last = tab.steps.last()
                last.snapshot.status shouldBe RealmPresentationSearchStatus.READY
            }
            first.steps.size shouldBe 1
            transport.publications.count { "service.from." in it.address.value } shouldBe 7
        }
    }

    test("a request to a search address no panel writes leaves the realm answering others") {
        served(realmSearch { awaitCancellation() }) {
            val searches = "service.to.realm.organization.organization.realm.user.ada.editor.presentation.search"
            listOf("garbage", "v", "v_w").forEach { token ->
                transport.deliver(
                    TransportDelivery.Message(
                        InboundMessage(
                            address = MessageAddress.of("$searches.$token"),
                            payload = byteArrayOf(),
                            replyTo = MessageAddress.of("$PANEL_REPLY_INBOX.refused"),
                        ),
                    ),
                )
            }

            Tab("ada", "search").start()
        }
    }

    test("a member who knows the token of another member's search cannot cancel it") {
        served(realmSearch { awaitCancellation() }) {
            val ada = Tab("ada", "search")
            ada.start()

            Tab("grace", "search").cancel() shouldBe CancelRealmPresentationSearchResult.NOT_FOUND_ERROR
            ada.cancel() shouldBe CancelRealmPresentationSearchResult.CANCELED
        }
    }

    test("a value that exactly fills one message is sent, and one byte more fails the search") {
        val fitting = "a".repeat(roomForText)
        served(
            realmSearch {
                partial(texts(fitting))
                partial(texts(fitting + "a"))
                complete()
            },
        ) {
            val tab = Tab("ada", "search")
            tab.start()
            eventually(5.seconds) { tab.steps.size shouldBe 2 }

            tab.sizes.first() shouldBe TRANSPORT_LIMITS.chunkBytes
            val sent = tab.steps.first()
            sent.snapshot.values shouldBe texts(fitting)
            val ending = tab.steps.last()
            ending.failure shouldBe "A search result is too large to send"
        }
    }

    test("values and guidance too large for one message arrive in several, in order and without loss") {
        val rows = texts(*Array(5) { "$it".repeat(roomForText / 2) })
        val guidance = listOf("g".repeat(roomForText - 100))
        served(
            realmSearch {
                partial(rows, guidance)
                complete()
            },
        ) {
            val tab = Tab("ada", "search")
            tab.start()
            eventually(5.seconds) {
                tab.steps
                    .lastOrNull()
                    ?.snapshot
                    ?.status shouldBe RealmPresentationSearchStatus.READY
            }

            val steps = tab.steps
            steps.map { it.sequence } shouldBe List(steps.size) { it + 1 }
            steps.flatMap { it.snapshot.values } shouldBe rows
            steps[steps.lastIndex - 1].snapshot.guidance shouldBe guidance
            steps.dropLast(1).map { it.snapshot.status }.toSet() shouldBe setOf(RealmPresentationSearchStatus.LOADING)
            tab.sizes.forEach { it shouldBeLessThanOrEqual TRANSPORT_LIMITS.chunkBytes }
        }
    }

    test("guidance or a failure reason no message can carry ends the search with a short reason") {
        val oversized = "a".repeat(TRANSPORT_LIMITS.chunkBytes)
        val searches =
            mapOf<String, RealmSearch<DataValue>>(
                "The guidance of a search is too large to send" to realmSearch { partial(emptyList(), listOf(oversized)) },
                "The search failed for a reason that is too large to send" to realmSearch { error(oversized) },
            )
        searches.forEach { (reason, search) ->
            served(search) {
                val tab = Tab("ada", "search")
                tab.start()
                eventually(5.seconds) { tab.steps.size shouldBe 1 }

                val ending = tab.steps.single()
                ending.sequence shouldBe 1
                ending.failure shouldBe reason
            }
        }
    }

    test("a denial whose reason no message can carry stays a denial, with a short reason") {
        served(realmSearch { throw RealmCapabilityPermissionDeniedException("a".repeat(TRANSPORT_LIMITS.chunkBytes)) }) {
            val tab = Tab("ada", "search")
            tab.start()
            eventually(5.seconds) { tab.steps.size shouldBe 1 }

            val ending = tab.steps.single().update
            val denied = ending.shouldBeInstanceOf<RealmPresentationSearchUpdate.PermissionDeniedErrorWrapper>().value
            denied.subscriptionId shouldBe validSearchRequest().subscriptionId
            denied.diagnostics.single().message shouldBe "Permission was denied for a reason that is too large to send"
        }
    }
}

/** How many ASCII letters one value holds when it is all the first step of a search carries and fills the message. */
private val roomForText: Int =
    run {
        val letters = TRANSPORT_LIMITS.chunkBytes / 2
        val update = searchSnapshot("search", RealmPresentationSearchStatus.LOADING, texts("a".repeat(letters)))
        val step = RealmPresentationSearchStep(sequence = 1, update = update)
        TRANSPORT_LIMITS.chunkBytes - (RealmPresentationSearchStep.serializer.toBytes(step).size - letters)
    }

private val RealmPresentationSearchStep.failure
    get() =
        update
            .shouldBeInstanceOf<RealmPresentationSearchUpdate.UnavailableErrorWrapper>()
            .value.diagnostics
            .single()
            .message

private val RealmPresentationSearchStep.snapshot
    get() = update.shouldBeInstanceOf<RealmPresentationSearchUpdate.SnapshotWrapper>().value

/** The presentation search routes of a Realm whose one capability answers with a given search. */
private class ServedSearch(
    private val routes: RouteFixture,
) {
    val transport get() = routes.transport

    /** One search of [user], as the panel tab that made the token [search] sees it. Every tab sends the same request. */
    inner class Tab(
        private val user: String,
        private val search: String,
    ) {
        private val scope = RealmActorRouteScope(routes.address.organizationId, routes.address.realmId, user)
        private val address = EditorPresentationSearchAddress(scope, search)

        val steps get() = routes.updates(scope.editorPresentationSearch(search), address)

        /** How many bytes each step took on the wire. */
        val sizes: List<Int>
            get() {
                val updates = scope.editorPresentationSearch(search).updates
                val to = updates.address.render(address)
                return transport.publications.filter { it.address == to }.map { it.payload.size }
            }

        suspend fun start() {
            val answer = routes.callAs(user, scope.editorPresentationSearch(search).initial, address, validSearchRequest())
            answer.shouldBeInstanceOf<RealmPresentationSearchUpdate.SnapshotWrapper>().value.status shouldBe
                RealmPresentationSearchStatus.LOADING
        }

        suspend fun cancel(): CancelRealmPresentationSearchResult =
            routes.callAs(
                user,
                scope.editorPresentationSearchCancel(search),
                EditorPresentationSearchCancelAddress(scope, search),
                CancelRealmPresentationSearchRequest(),
            )
    }
}

private suspend fun served(
    search: RealmSearch<DataValue>,
    test: suspend ServedSearch.() -> Unit,
) {
    val artifact = createTempDirectory("search-provider")
    val searches = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    try {
        RealmCatalogStore().use { catalogs ->
            catalogs.replace(searchCatalog(artifact, FixtureSearch(search)))
            RealmFixture.core().use { realm ->
                val source = CapabilityRealmPresentationSearchSource(searches, catalogs, realm.views)
                RouteFixture { address, _ -> communicatorRoutes { RealmPresentationSearchRoutes(source, address).register(this) } }
                    .use { ServedSearch(it).test() }
            }
        }
    } finally {
        searches.cancel()
        artifact.toFile().deleteRecursively()
    }
}
