@file:OptIn(GeneratedSdkApi::class)

package com.typewritermc.realm.routes

import com.typewritermc.authoring.GeneratedSdkApi
import com.typewritermc.capability.RealmCapabilityProvider
import com.typewritermc.capability.RealmCapabilityRuntime
import com.typewritermc.capability.RealmSearch
import com.typewritermc.capability.RealmSearchCapabilityProvider
import com.typewritermc.capability.RealmSearchContext
import com.typewritermc.capability.RealmSearchEmitter
import com.typewritermc.capability.realmSearch
import com.typewritermc.discovery.CapabilityOwnerResolver
import com.typewritermc.discovery.CatalogAssemblyContext
import com.typewritermc.discovery.DeploymentFacts
import com.typewritermc.discovery.DiscoveryDomains
import com.typewritermc.discovery.GENERATED_PROVIDER_INDEX_PATH
import com.typewritermc.discovery.GeneratedCapabilityProvider
import com.typewritermc.discovery.GeneratedProviderArtifact
import com.typewritermc.discovery.GeneratedProviderDeployment
import com.typewritermc.discovery.GeneratedProviderIndex
import com.typewritermc.discovery.GeneratedProviderIndexEntry
import com.typewritermc.discovery.GeneratedProviderKind
import com.typewritermc.discovery.GeneratedProviderLoader
import com.typewritermc.discovery.assemble
import com.typewritermc.imprint.ArtifactId
import com.typewritermc.imprint.COMMON_SOURCE_PART
import com.typewritermc.library.tag
import com.typewritermc.library.taxonomy
import com.typewritermc.realm.authoring.AuthoringLease
import com.typewritermc.realm.authoring.AuthoringView
import com.typewritermc.realm.authoring.AuthoringViewStore
import com.typewritermc.realm.catalog.RealmCatalogIncarnation
import com.typewritermc.realm.catalog.RealmCatalogStore
import com.typewritermc.realm.testing.RealmFixture
import com.typewritermc.realm.testing.withSetup
import com.typewritermc.setup.setup
import com.typewritermc.types.use
import de.infix.testBalloon.framework.core.testSuite
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.assertions.withClue
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldStartWith
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import skirout.editor.v1.authoring.AuthoringObservationId
import skirout.editor.v1.capability.SearchCapabilityDefinition
import skirout.editor.v1.search.RealmPresentationSearchRequest
import skirout.editor.v1.search.RealmPresentationSearchStatus
import skirout.editor.v1.search.RealmPresentationSearchUpdate
import skirout.editor.v1.search.RealmSearchQuery
import skirout.editor.v1.type_catalog.CapabilityId
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.DataValue
import skirout.editor.v1.type_catalog.ScalarKind
import skirout.editor.v1.type_catalog.TypeUse
import java.nio.file.Path
import kotlin.io.path.createParentDirectories
import kotlin.io.path.createTempDirectory
import kotlin.io.path.writeBytes
import kotlin.io.path.writeText
import kotlin.time.Duration.Companion.seconds

/** What a search publishes, how it ends and what it leaves behind. */
val RealmPresentationSearchLifetimeTest by testSuite {
    test("a finished search releases its view and its subscription") {
        lifetime {
            source.watch(searchId, request, published::add)
            views.open shouldBe 1

            scope.runCurrent()

            published.map { it.status } shouldBe listOf(RealmPresentationSearchStatus.READY)
            shouldBeReleased()
        }
    }

    test("cancelling a search that is still being prepared stops it") {
        lifetime {
            views.duringCapture { source.cancel(searchId) shouldBe true }

            source.watch(searchId, request, published::add)
            scope.runCurrent()

            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }

    test("a newer request replaces one that is still being prepared") {
        lifetime {
            val newer = mutableListOf<RealmPresentationSearchUpdate>()
            views.duringCapture {
                scope.backgroundScope.launch(start = CoroutineStart.UNDISPATCHED) { source.watch(searchId, request, newer::add) }
            }

            source.watch(searchId, request, published::add)
            scope.runCurrent()

            published.shouldBeEmpty()
            newer.map { it.status } shouldBe listOf(RealmPresentationSearchStatus.READY)
            shouldBeReleased()
        }
    }

    test("a newer request stops the previous search, also when the newer one is refused") {
        lifetime {
            var searching = false
            provider = {
                searching = true
                try {
                    awaitCancellation()
                } finally {
                    searching = false
                }
            }
            source.watch(searchId, request, published::add)
            scope.runCurrent()
            searching shouldBe true

            val refused = source.watch(searchId, request.copy(capabilityId = CapabilityId(value = "gone")), published::add)
            scope.runCurrent()

            refused.status shouldBe RealmPresentationSearchStatus.SEARCH_FAILED_ERROR
            searching shouldBe false
            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }

    test("a search over an operation selection reports saved resources that changed instead of what it found") {
        lifetime {
            val saved = CompletableDeferred<Unit>()
            provider = {
                saved.await()
                partial(texts("alex"))
                complete()
            }
            source.watch(searchId, request, published::add)
            realm.withSetup(setup("late") { taxonomy { tags.tag("late") { handle } } })

            saved.complete(Unit)
            scope.runCurrent()

            published
                .single()
                .shouldBeInstanceOf<RealmPresentationSearchUpdate.StaleObservationErrorWrapper>()
                .value.observation.actual shouldBe AuthoringObservationId(value = views.read { it.observationId })
            shouldBeReleased()
        }
    }

    test("a search leaves nothing behind when its scope ends before it runs") {
        lifetime {
            source.watch(searchId, request, published::add)
            searches.cancel()
            scope.runCurrent()

            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }

    test("a search asked of an ended scope leaves nothing behind") {
        lifetime {
            searches.cancel()
            source.watch(searchId, request, published::add)
            scope.runCurrent()

            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }

    test("a fatal failure while preparing a search reaches the caller and releases the view") {
        lifetime {
            views.brokenRoot = NoClassDefFoundError("fixture")

            shouldThrow<NoClassDefFoundError> { source.watch(searchId, request, published::add) }
            scope.runCurrent()

            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }

    test("a cancelled search publishes neither the rows nor the failure it still produces") {
        val late =
            mapOf<String, suspend RealmSearchEmitter<DataValue>.() -> Unit>(
                "rows" to { partial(texts("alex")) },
                "failure" to { error("Too late") },
            )
        late.forEach { (outcome, produce) ->
            lifetime {
                provider = {
                    source.cancel(searchId) shouldBe true
                    produce()
                }

                source.watch(searchId, request, published::add)
                scope.runCurrent()

                withClue(outcome) { published.shouldBeEmpty() }
                shouldBeReleased()
            }
        }
    }

    test("a capability search is over once its provider completes, even when the provider never returns") {
        capabilityLifetime(
            realmSearch {
                partial(listOf(DataValue.StringValueWrapper("alex")))
                complete()
                awaitCancellation()
            },
        ) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()

            published.map { it.status } shouldBe listOf(RealmPresentationSearchStatus.LOADING, RealmPresentationSearchStatus.READY)
            shouldBeReleased()
        }
    }

    test("a capability search publishes every value once, and completing repeats none") {
        capabilityLifetime(
            realmSearch {
                partial(texts("alex"))
                partial(texts("bo"))
                complete()
            },
        ) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()

            published.map { it.status to it.values } shouldBe
                listOf(
                    RealmPresentationSearchStatus.LOADING to texts("alex"),
                    RealmPresentationSearchStatus.LOADING to texts("bo"),
                    RealmPresentationSearchStatus.READY to emptyList(),
                )
        }
    }

    test("an update too large for one message goes out in parts, and only the last says what the update says as a whole") {
        val rows = texts("alex", "bo", "cy", "di", "ed")
        capabilityLifetime(
            realmSearch {
                partial(rows, guidance = listOf("Type more"))
                complete()
            },
        ) {
            source.watch(searchId, validSearchRequest()) { update ->
                if (update.values.size + update.guidance.size > 1) throw SearchUpdateTooLarge()
                published += update
            }
            scope.runCurrent()

            published.flatMap { it.values } shouldBe rows
            published.map { it.guidance } shouldBe List(rows.size) { emptyList<String>() } + listOf(listOf("Type more"), emptyList())
            published.map { it.status } shouldBe
                List(rows.size + 1) { RealmPresentationSearchStatus.LOADING } + RealmPresentationSearchStatus.READY
            shouldBeReleased()
        }
    }

    test("a value or guidance no message can carry fails the search with a reason and releases it") {
        val tooLarge =
            mapOf<String, suspend RealmSearchEmitter<DataValue>.() -> Unit>(
                "A search result is too large to send" to { partial(texts("alex")) },
                "The guidance of a search is too large to send" to { partial(emptyList(), guidance = listOf("Type more")) },
            )
        tooLarge.forEach { (reason, produce) ->
            capabilityLifetime(
                realmSearch {
                    produce()
                    complete()
                },
            ) {
                source.watch(searchId, validSearchRequest()) { update ->
                    if (update.values.isNotEmpty() || update.guidance.isNotEmpty()) throw SearchUpdateTooLarge()
                    published += update
                }
                scope.runCurrent()

                published.single().failure shouldBe reason
                shouldBeReleased()
            }
        }
    }

    test("a failure whose reason no message can carry still ends the search") {
        capabilityLifetime(realmSearch { error("Fixture search broke") }) {
            source.watch(searchId, validSearchRequest()) { update ->
                if (update.failure == "Fixture search broke") throw SearchUpdateTooLarge()
                published += update
            }
            scope.runCurrent()

            published.single().failure shouldBe "The search failed for a reason that is too large to send"
            shouldBeReleased()
        }
    }

    test("a search cancelled between the parts of an update sends no further part") {
        capabilityLifetime(
            realmSearch {
                partial(texts("alex", "bo", "cy"))
                complete()
            },
        ) {
            source.watch(searchId, validSearchRequest()) { update ->
                if (update.values.size > 1) throw SearchUpdateTooLarge()
                published += update
                source.cancel(searchId) shouldBe true
            }
            scope.runCurrent()

            published.flatMap { it.values } shouldBe texts("alex")
            shouldBeReleased()
        }
    }

    test("every part of an update gives a search the whole stall limit again") {
        capabilityLifetime(
            realmSearch {
                partial(texts("alex", "bo", "cy"))
                complete()
            },
        ) {
            source.watch(searchId, validSearchRequest()) { update ->
                if (update.values.size > 1) throw SearchUpdateTooLarge()
                delay(SEARCH_STALL_LIMIT - 1.seconds)
                published += update
            }
            scope.advanceTimeBy(SEARCH_STALL_LIMIT * 4)

            published.flatMap { it.values } shouldBe texts("alex", "bo", "cy")
            published.last().status shouldBe RealmPresentationSearchStatus.READY
            shouldBeReleased()
        }
    }

    test("two tabs with one subscription ID run apart, and cancelling one leaves the other") {
        val release = CompletableDeferred<Unit>()
        capabilityLifetime(
            realmSearch {
                release.await()
                partial(texts("alex"))
                complete()
            },
        ) {
            val other = mutableListOf<RealmPresentationSearchUpdate>()
            source.watch(searchId, validSearchRequest(), published::add)
            source.watch(searchId.copy(search = "other tab"), validSearchRequest(), other::add)
            scope.runCurrent()

            source.cancel(searchId) shouldBe true
            release.complete(Unit)
            scope.runCurrent()

            published.shouldBeEmpty()
            other.map { it.status } shouldBe listOf(RealmPresentationSearchStatus.LOADING, RealmPresentationSearchStatus.READY)
            shouldBeReleased()
        }
    }

    test("a member cannot cancel the search of another member") {
        capabilityLifetime(realmSearch { awaitCancellation() }) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()

            source.cancel(searchId.copy(user = "another member")) shouldBe false
            source.cancel(searchId) shouldBe true
            scope.runCurrent()
            shouldBeReleased()
        }
    }

    test("a search its panel abandoned ends once it finds nothing for the stall limit") {
        capabilityLifetime(realmSearch { awaitCancellation() }) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.advanceTimeBy(SEARCH_STALL_LIMIT)
            published.shouldBeEmpty()

            scope.runCurrent()

            published.single().failure shouldBe STALLED
            shouldBeReleased()
        }
    }

    test("every value found gives a search the whole stall limit again, and an empty batch does not") {
        val step = SEARCH_STALL_LIMIT - 1.seconds
        capabilityLifetime(
            realmSearch {
                repeat(3) { found ->
                    delay(step)
                    partial(texts("$found"))
                }
                delay(step)
                partial(emptyList())
                awaitCancellation()
            },
        ) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.advanceTimeBy(step * 3 + SEARCH_STALL_LIMIT)
            published.flatMap { it.values } shouldBe texts("0", "1", "2")
            published.map { it.status }.toSet() shouldBe setOf(RealmPresentationSearchStatus.LOADING)

            scope.runCurrent()

            published.last().failure shouldBe STALLED
            shouldBeReleased()
        }
    }

    test("a stalled capability search releases its catalog at the limit, also when its failure cannot be sent") {
        capabilityLifetime(realmSearch { partial(texts("alex")) }) {
            source.watch(searchId, validSearchRequest()) { update ->
                published += update
                awaitCancellation()
            }
            scope.advanceTimeBy(SEARCH_STALL_LIMIT)
            published.map { it.values } shouldBe listOf(texts("alex"))

            scope.runCurrent()

            published.last().failure shouldBe STALLED
            catalogShouldBeReleased()
            scope.advanceTimeBy(FAILURE_DELIVERY_LIMIT + 1.seconds)
            published.size shouldBe 2
            source.cancel(searchId) shouldBe false
        }
    }

    test("a stalled search over an operation selection releases its view at the limit, also when its failure cannot be sent") {
        lifetime {
            source.watch(searchId, request) { update ->
                published += update
                awaitCancellation()
            }
            scope.advanceTimeBy(SEARCH_STALL_LIMIT)
            views.open shouldBe 1

            scope.runCurrent()

            published.last().failure shouldBe STALLED
            views.open shouldBe 0
            scope.advanceTimeBy(FAILURE_DELIVERY_LIMIT + 1.seconds)
            published.size shouldBe 2
            shouldBeReleased()
        }
    }

    test("a capability search releases its catalog when its provider fails") {
        capabilityLifetime(realmSearch { error("Fixture search broke") }) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()

            published.single().failure shouldBe "Fixture search broke"
            shouldBeReleased()
        }
    }

    test("a capability search fails when its provider returns without completing") {
        capabilityLifetime(realmSearch { partial(listOf(DataValue.StringValueWrapper("alex"))) }) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()

            published.map { it.status } shouldBe listOf(RealmPresentationSearchStatus.LOADING, null)
            published.last().failure shouldBe "Realm search ended before it was complete"
            shouldBeReleased()
        }
    }

    test("a capability search fails when its provider runs out of its own time") {
        capabilityLifetime(realmSearch { withTimeout(1.seconds) { awaitCancellation() } }) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.advanceTimeBy(2.seconds)

            published.single().failure shouldStartWith "Timed out"
            shouldBeReleased()
        }
    }

    test("a capability search ends once when its provider fails after completing") {
        capabilityLifetime(
            realmSearch {
                try {
                    complete()
                } finally {
                    error("Fixture cleanup broke")
                }
            },
        ) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()

            published.single().failure shouldBe "Fixture cleanup broke"
            shouldBeReleased()
        }
    }

    test("a cancelled capability search stays silent, also when stopping its provider fails") {
        capabilityLifetime(
            realmSearch {
                try {
                    awaitCancellation()
                } finally {
                    error("Fixture cleanup broke")
                }
            },
        ) {
            source.watch(searchId, validSearchRequest(), published::add)
            scope.runCurrent()
            source.cancel(searchId) shouldBe true
            scope.runCurrent()

            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }

    test("a search fails when its provider gives up while it is still wanted") {
        lifetime {
            provider = { throw CancellationException("Fixture provider gave up") }

            source.watch(searchId, request, published::add)
            scope.runCurrent()

            published.single().failure shouldBe "Fixture provider gave up"
            shouldBeReleased()
        }
    }

    test("a capability search leaves nothing behind when it is cancelled before it runs") {
        capabilityLifetime(realmSearch { complete() }) {
            source.watch(searchId, validSearchRequest(), published::add)
            source.cancel(searchId) shouldBe true
            scope.runCurrent()

            published.shouldBeEmpty()
            shouldBeReleased()
        }
    }
}

/** A search over the operation selection of one tag of [realm], whose view it holds, answered by [provider]. */
private class SearchLifetime(
    val scope: TestScope,
    val realm: RealmFixture,
    val request: RealmPresentationSearchRequest,
    catalogs: RealmCatalogStore,
) {
    val views = ObservedViews(realm.views)

    /** The scope the source runs its searches in, which a test can end. */
    val searches = CoroutineScope(scope.backgroundScope.coroutineContext + Job(scope.backgroundScope.coroutineContext[Job]))
    val source = CapabilityRealmPresentationSearchSource(searches, catalogs, views)
    val published = mutableListOf<RealmPresentationSearchUpdate>()
    var provider: suspend RealmSearchEmitter<DataValue>.() -> Unit = { complete() }

    fun shouldBeReleased() {
        withClue("captured views still open") { views.open shouldBe 0 }
        withClue("subscription still active") { source.cancel(searchId) shouldBe false }
    }
}

private fun lifetime(test: suspend SearchLifetime.() -> Unit) =
    runTest {
        withSetup(setup("tag") { taxonomy { tags.tag("tag") { handle } } }) { tag ->
            lateinit var lifetime: SearchLifetime
            withSearchCatalog(realmSearch { lifetime.provider(this) }, generation) { catalogs, _ ->
                val request = validSearchRequest().copy(generation = generation, operationContext = operations.searchContext(tag.resource))
                lifetime = SearchLifetime(this@runTest, this@withSetup, request, catalogs)
                lifetime.test()
            }
        }
    }

/** A search source over a catalog whose one capability is a text search that answers with a given search. */
private class CapabilityLifetime(
    val scope: TestScope,
    private val catalogs: RealmCatalogStore,
    private val deployment: GeneratedProviderDeployment,
    views: AuthoringViewStore,
) {
    val source = CapabilityRealmPresentationSearchSource(scope.backgroundScope, catalogs, views)
    val published = mutableListOf<RealmPresentationSearchUpdate>()

    fun shouldBeReleased() {
        withClue("subscription still active") { source.cancel(searchId) shouldBe false }
        catalogShouldBeReleased()
    }

    /** Closes the store, after which only a lease a search still holds keeps the deployment open. */
    fun catalogShouldBeReleased() {
        catalogs.close()
        withClue("catalog still leased") {
            shouldThrow<IllegalStateException> { deployment.retain() }.message shouldBe "Generated provider deployment is closed."
        }
    }
}

private fun capabilityLifetime(
    search: RealmSearch<DataValue>,
    test: suspend CapabilityLifetime.() -> Unit,
) = runTest {
    withSearchCatalog(search, validSearchRequest().generation) { catalogs, deployment ->
        RealmFixture.core().use { realm -> CapabilityLifetime(this, catalogs, deployment, realm.views).test() }
    }
}

/** Runs [test] with a store that holds the catalog of [searchCatalog] as [generation], and the deployment it came from. */
private suspend fun withSearchCatalog(
    search: RealmSearch<DataValue>,
    generation: CatalogGeneration,
    test: suspend (RealmCatalogStore, GeneratedProviderDeployment) -> Unit,
) {
    val artifact = createTempDirectory("search-provider")
    try {
        val incarnation = searchCatalog(artifact, FixtureSearch(search), generation)
        RealmCatalogStore().use { catalogs ->
            catalogs.replace(incarnation)
            test(catalogs, incarnation.deployment)
        }
    } finally {
        artifact.toFile().deleteRecursively()
    }
}

/** The catalog of [validSearchRequest], loaded the way a deployment loads one, from an artifact written to [directory]. */
internal fun searchCatalog(
    directory: Path,
    search: FixtureSearch,
    generation: CatalogGeneration = validSearchRequest().generation,
): RealmCatalogIncarnation {
    val provider = FixtureSearchProvider::class.java
    val classFile = provider.name.replace('.', '/') + ".class"
    val index = GeneratedProviderIndexEntry(GeneratedProviderKind.Capability, provider.name, COMMON_SOURCE_PART, "search-fixture")
    directory.resolve(classFile).createParentDirectories().writeBytes(
        requireNotNull(provider.classLoader.getResourceAsStream(classFile)).use { it.readBytes() },
    )
    directory.resolve(GENERATED_PROVIDER_INDEX_PATH).createParentDirectories().writeText(GeneratedProviderIndex.render(listOf(index)))
    val deployment =
        GeneratedProviderLoader().load(
            listOf(GeneratedProviderArtifact(ArtifactId("search-fixture"), directory)),
            DeploymentFacts(),
            DiscoveryDomains.Realm,
            runtimeServices = mapOf(FixtureSearch::class.java to search),
        )
    val assembly = deployment.providers.contributions.assemble(CatalogAssemblyContext(generation))
    return RealmCatalogIncarnation(assembly, deployment)
}

/** The capability of [validSearchRequest], answering every request with [search]. */
internal class FixtureSearch(
    private val search: RealmSearch<DataValue>,
) : RealmSearchCapabilityProvider {
    override val descriptor =
        SearchCapabilityDefinition(
            capabilityId = validSearchRequest().capabilityId,
            requestType = TypeUse.ScalarWrapper(ScalarKind.TEXT),
            resultType = TypeUse.ScalarWrapper(ScalarKind.TEXT),
        )

    override fun invoke(
        context: RealmSearchContext,
        runtime: RealmCapabilityRuntime,
        payload: DataValue,
        query: RealmSearchQuery,
    ): RealmSearch<DataValue> = search
}

/** The provider class the artifact of [searchCatalog] holds. The deployment constructs its own copy with the test's [search]. */
internal class FixtureSearchProvider(
    private val search: FixtureSearch,
) : GeneratedCapabilityProvider {
    override fun bind(resolver: CapabilityOwnerResolver): RealmCapabilityProvider = search
}

private val RealmPresentationSearchUpdate.status: RealmPresentationSearchStatus?
    get() = (this as? RealmPresentationSearchUpdate.SnapshotWrapper)?.value?.status

private val RealmPresentationSearchUpdate.values: List<DataValue>
    get() = (this as? RealmPresentationSearchUpdate.SnapshotWrapper)?.value?.values.orEmpty()

private val RealmPresentationSearchUpdate.guidance: List<String>
    get() = (this as? RealmPresentationSearchUpdate.SnapshotWrapper)?.value?.guidance.orEmpty()

/** The reason a search gives that found nothing for [SEARCH_STALL_LIMIT]. */
private const val STALLED = "The search was stopped because nothing new arrived for 2 minutes"

/** The one reason this update gives for the search being unavailable. */
private val RealmPresentationSearchUpdate.failure: String
    get() =
        shouldBeInstanceOf<RealmPresentationSearchUpdate.UnavailableErrorWrapper>()
            .value.diagnostics
            .single()
            .message

/** The Realm's own views, which count the captures still open and let a test act while a search is being prepared. */
private class ObservedViews(
    private val views: AuthoringViewStore,
) : AuthoringViewStore by views {
    private var duringCapture: () -> Unit = {}
    var open = 0
        private set

    /** Thrown when a capture's view is read, as reading a view whose extension code cannot be linked does. */
    var brokenRoot: Throwable? = null

    /** Runs [action] once, while the next capture is being taken. */
    fun duringCapture(action: () -> Unit) {
        duringCapture = action
    }

    override fun capture(): AuthoringLease {
        val lease = views.capture()
        open++
        duringCapture.also { duringCapture = {} }()
        return object : AuthoringLease {
            private var closed = false
            override val root: AuthoringView get() = brokenRoot?.let { throw it } ?: lease.root

            override fun close() {
                if (!closed) open--
                closed = true
                lease.close()
            }
        }
    }
}
