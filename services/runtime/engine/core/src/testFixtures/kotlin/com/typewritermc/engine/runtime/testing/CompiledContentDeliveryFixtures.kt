@file:OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)

package com.typewritermc.engine.runtime.testing

import com.typewritermc.engine.PUBLISHED_CONTENT_FORMAT_REVISION
import com.typewritermc.engine.runtime.EngineContentDeliveryHealth
import com.typewritermc.engine.runtime.MessagingEngineContentDelivery
import com.typewritermc.engine.runtime.engineScope
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.artifact.PublishSharedArtifact
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.artifact.SharedArtifactId
import com.typewritermc.loader.api.artifact.SharedArtifactProvenance
import com.typewritermc.loader.api.artifact.SharedArtifactRevision
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkKind
import com.typewritermc.loader.api.work.WorkRuntime
import com.typewritermc.loader.api.work.WorkSubject
import com.typewritermc.loader.api.work.testing.RecordedWork
import com.typewritermc.loader.api.work.testing.WorkEvent
import com.typewritermc.protocol.transport.RealmRouteScope
import com.typewritermc.protocol.transport.generated.authoringCompiledChanged
import com.typewritermc.protocol.transport.generated.authoringCompiledQuery
import com.typewritermc.services.libs.communicator.client.Communicator
import com.typewritermc.services.libs.communicator.testing.FakeMessageTransport
import com.typewritermc.services.libs.communicator.transport.InboundMessage
import com.typewritermc.services.libs.communicator.transport.OutboundMessage
import com.typewritermc.services.libs.communicator.transport.TransportDelivery
import com.typewritermc.services.libs.communicator.transport.TransportResult
import com.typewritermc.services.libs.filetransfer.blob.ArtifactDigest
import com.typewritermc.services.libs.filetransfer.blob.BlobMetadata
import com.typewritermc.services.libs.telemetry.serviceTelemetry
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import io.opentelemetry.api.OpenTelemetry
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineName
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import skirout.editor.v1.compiled_content.CompiledContentChanged
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.compiled_content.QueryPublishedContentResponse
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.PublicationId
import java.util.concurrent.CountDownLatch
import kotlin.time.Duration.Companion.milliseconds
import kotlin.time.Duration.Companion.seconds

private const val REALM = "realm"
private val queryAddress = RealmRouteScope(organizationId = "organization", realmId = REALM)

/** The deadline the authoring compiled query waits for an answer before it times out. */
val queryDeadline get() = queryAddress.authoringCompiledQuery.timeout

/** A content delivery for [REALM] over a communicator on [transport], with its host built by [deliveryHost]. */
fun TestScope.delivery(
    transport: FakeMessageTransport,
    telemetry: TelemetryTestHarness,
) = MessagingEngineContentDelivery(
    deliveryHost(
        HostedMessagingSession(
            1,
            "organization",
            Communicator(transport, telemetry.telemetry, ContextPropagators.noop()),
            com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets,
        ),
        telemetry,
    ),
    REALM,
    backgroundScope,
)

/** The reply of a realm that has no published content: the query answers with an absent response. */
fun absentContentReply(request: OutboundMessage): TransportResult<InboundMessage> =
    TransportResult.Success(
        InboundMessage(
            request.address,
            queryAddress.authoringCompiledQuery.replies.codec
                .encode(QueryPublishedContentResponse.createAbsent()),
        ),
    )

/** The reply of a realm whose selected publication has no outputs, so loading it fetches no blob. */
fun emptyContentReply(request: OutboundMessage): TransportResult<InboundMessage> =
    TransportResult.Success(
        InboundMessage(
            request.address,
            queryAddress.authoringCompiledQuery.replies.codec
                .encode(
                    QueryPublishedContentResponse.ContentWrapper(
                        PublishedContent(
                            publication = PublicationId(value = "publication:empty"),
                            formatRevision = PUBLISHED_CONTENT_FORMAT_REVISION,
                            catalog = CatalogGeneration(value = "empty"),
                            implementationToken = "implementation",
                            outputs = emptyList(),
                        ),
                    ),
                ),
        ),
    )

/** The Realm's notice that the selected publication changed, as the delivery's change subscription receives it. */
suspend fun compiledChangedNotice(telemetry: TelemetryTestHarness): TransportDelivery {
    val scratch = FakeMessageTransport()
    Communicator(scratch, telemetry.telemetry, ContextPropagators.noop())
        .publish(
            queryAddress.authoringCompiledChanged,
            queryAddress,
            CompiledContentChanged(generation = CatalogGeneration(value = "next")),
        )
    val sent = scratch.publications.single()
    scratch.close()
    return TransportDelivery.Message(InboundMessage(sent.address, sent.payload, headers = sent.headers))
}

/** A runtime host with [session] as its messaging session; shared artifact calls fail, as no test uses them. */
fun deliveryHost(
    session: HostedMessagingSession,
    telemetry: TelemetryTestHarness,
    inFlight: InFlightWork = InFlightWork(),
) = object : HostedRuntimeHost {
    override val messaging = MutableStateFlow<HostedMessagingSession?>(session)
    override val openTelemetry = telemetry.openTelemetry
    override val work = inFlight.of(WorkRuntime("engine"))
    override val sharedArtifacts = RefusingSharedArtifacts
}

/** Shared artifacts no test reaches: every call fails, so a test that does reach one sees it. */
object RefusingSharedArtifacts : SharedArtifactAccess {
    override suspend fun publish(command: PublishSharedArtifact): Nothing = error("No content was returned")

    override suspend fun delete(
        id: SharedArtifactId,
        expectedRevision: SharedArtifactRevision,
        provenance: SharedArtifactProvenance,
    ): Nothing = error("No content was returned")

    override suspend fun catalog(): Nothing = error("No content was returned")

    override suspend fun metadata(digest: ArtifactDigest): Nothing = error("No content was returned")

    override suspend fun fetch(digest: ArtifactDigest): Nothing = error("No content was returned")

    override suspend fun store(
        expected: BlobMetadata,
        content: ByteArray,
    ): Nothing = error("No content was returned")
}

/**
 * What the work of a delivery on a real engine scope showed while its content apply blocked its own task: the name and
 * kind of every open item ([whileBlocked]) and the subjects of the open `content apply` items ([applySubjects]), the
 * kind of the task the apply launched on the engine scope ([reaction]), and the kinds of the work that began after the
 * apply ([afterwards]).
 */
class BlockedApply(
    val whileBlocked: List<Pair<String, WorkKind>>,
    val applySubjects: List<Set<WorkSubject>?>,
    val reaction: List<WorkKind>,
    val afterwards: List<WorkKind>,
)

/**
 * Delivers content whose apply launches a task on the engine scope and then blocks its own task, as a slow install
 * does, and records the work while it blocks and after. A [noticed] apply follows a change notice after a first query
 * found no content; otherwise the first query's answer is applied with no notice at all.
 */
suspend fun blockedApply(noticed: Boolean): BlockedApply =
    TelemetryTestHarness.create().use { telemetry ->
        val recorded = RecordedWork()
        val scope = engineScope(recorded.runtime, OpenTelemetry.noop().serviceTelemetry("engine test"))
        val transport = FakeMessageTransport()
        if (noticed) transport.respondWith { request, _ -> absentContentReply(request) }
        transport.respondWith { request, _ -> emptyContentReply(request) }
        val session =
            HostedMessagingSession(
                1,
                "organization",
                Communicator(transport, telemetry.telemetry, ContextPropagators.noop()),
                com.typewritermc.services.libs.communicator.testing.UnreachableKeyValueBuckets,
            )
        val delivery = MessagingEngineContentDelivery(deliveryHost(session, telemetry, recorded.work), REALM, scope)
        val blocking = CompletableDeferred<Unit>()
        val release = CountDownLatch(1)
        delivery.start {
            scope.launch(CoroutineName("reaction")) {}
            blocking.complete(Unit)
            release.await()
        }
        if (noticed) {
            withTimeout(10.seconds) { while (delivery.health.value != EngineContentDeliveryHealth.Watching) delay(1.milliseconds) }
            transport.deliver(compiledChangedNotice(telemetry))
        }
        withTimeout(10.seconds) { blocking.await() }
        // Work that is not the apply's, such as the reaction or the notice's receipt, ends soon after; the apply's stays.
        withTimeoutOrNull(2.seconds) { while (recorded.work.items.any { it.kind != WorkKind.Stimulus }) delay(1.milliseconds) }
        val open = recorded.work.items
        release.countDown()
        withTimeout(10.seconds) { while (delivery.health.value !is EngineContentDeliveryHealth.Active) delay(1.milliseconds) }
        val applied = recorded.events.size
        delivery.stop()
        transport.close()
        scope.cancel()
        val began = recorded.events.filterIsInstance<WorkEvent.Began>()
        BlockedApply(
            whileBlocked = open.map { it.name to it.kind },
            applySubjects = open.filter { it.name == "content apply" }.map { it.subjects },
            reaction = began.filter { it.name == "engine task reaction" }.map { it.kind },
            afterwards =
                recorded.events
                    .drop(applied)
                    .filterIsInstance<WorkEvent.Began>()
                    .map { it.kind },
        )
    }
