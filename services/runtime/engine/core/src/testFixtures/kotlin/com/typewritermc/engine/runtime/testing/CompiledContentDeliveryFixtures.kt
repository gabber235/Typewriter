@file:OptIn(kotlinx.coroutines.ExperimentalCoroutinesApi::class)

package com.typewritermc.engine.runtime.testing

import com.typewritermc.engine.PUBLISHED_CONTENT_FORMAT_REVISION
import com.typewritermc.engine.runtime.MessagingEngineContentDelivery
import com.typewritermc.loader.api.HostedMessagingSession
import com.typewritermc.loader.api.HostedRuntimeHost
import com.typewritermc.loader.api.artifact.PublishSharedArtifact
import com.typewritermc.loader.api.artifact.SharedArtifactAccess
import com.typewritermc.loader.api.artifact.SharedArtifactId
import com.typewritermc.loader.api.artifact.SharedArtifactProvenance
import com.typewritermc.loader.api.artifact.SharedArtifactRevision
import com.typewritermc.loader.api.work.InFlightWork
import com.typewritermc.loader.api.work.WorkRuntime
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
import com.typewritermc.services.libs.telemetry.testing.TelemetryTestHarness
import io.opentelemetry.context.propagation.ContextPropagators
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.test.TestScope
import skirout.editor.v1.compiled_content.CompiledContentChanged
import skirout.editor.v1.compiled_content.PublishedContent
import skirout.editor.v1.compiled_content.QueryPublishedContentResponse
import skirout.editor.v1.type_catalog.CatalogGeneration
import skirout.editor.v1.type_catalog.PublicationId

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
